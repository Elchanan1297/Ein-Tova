using EinTova.Business.Dashboard;
using EinTova.Business.Music;
using EinTova.Business.SaveTheDate;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Auth;
using EinTova.Models.Music;
using Microsoft.Extensions.Caching.Memory;

namespace EinTova.Business.Phone;

/// <summary>
/// המשחק בטלפון כשר, דרך שלוחת API בימות המשיח. כל הקשה = בקשה אחת, וימות שולחת בכל בקשה
/// את כל מה שהוקש עד עכשיו בשיחה. לכן לכל שאלה משתנה משלה (a1, a2...), וכך יודעים מה כבר נענה.
/// החוקים (ניסיון אחד, טיימר בשרת, ניקוד) הם אותן פרוצדורות של האפליקציה; בטלפון יש זמן נוסף (IvrExtraSec).
/// בזמן הגמר המוזיקלי (מסך מעבר, שאלה או חשיפה) הגמר קודם למשחק: השיר באולם, והתשובות מוקראות כאן (משתנה m{QuestionId}).
/// </summary>
public interface IPhoneGameService
{
    /// <summary>הפרמטרים שימות שלחה (ApiPhone, ApiCallId, hangup, והמשתנים שהוקשו) → הטקסט להחזיר</summary>
    Task<string> HandleAsync(IReadOnlyDictionary<string, string> p);
}

internal sealed class PhoneGameService(
    AuthRepository auth, GameRepository game, SettingsRepository settings, SaveTheDateGate gate, IMemoryCache cache, DashboardSignal dashboard,
    IMusicService music)
    : IPhoneGameService
{
    const int PhoneTries = 3;
    /// <summary>כמה שניות מחכים להקשה אחרי שההקראה נגמרה (אחר כך שואלים שוב, והשרת סופר את הזמן האמיתי)</summary>
    const int WaitSec = 10;
    const string Thanks = "תודה ולהתראות";

    public async Task<string> HandleAsync(IReadOnlyDictionary<string, string> p)
    {
        if (Get(p, "hangup") == "yes") return "";

        var (guest, ask) = await IdentifyAsync(p);
        if (guest is null) return ask!;
        dashboard.Touch(); // שחקן בטלפון: התחלה, תשובה או סיום

        if (await gate.IsLockedAsync())
            return Yemot.Bye(["המשחק עוד לא נפתח", "נשמח לשמוע אתכם בערב עצמו", Thanks]);

        if (await FinaleAsync(p, guest) is { } finale) return finale;

        await game.PhoneJoinAttemptAsync(guest.GuestId);
        var (head, options) = await game.NextQuestionAsync(guest.GuestId);
        string status = head.Status;

        if (status == "NoAttempt")
        {
            if (Get(p, "go") != "1") return await IntroAsync(guest);
            dynamic start = await game.StartAttemptAsync(guest.GuestId);
            string s = start.Status;
            if (s == "Closed") return ClosedBye();
            if (s == "NoQuestions") return Yemot.Bye(["עוד אין שאלות במשחק", Thanks]);
            await game.PhoneJoinAttemptAsync(guest.GuestId);
            (head, options) = await game.NextQuestionAsync(guest.GuestId);
            return AskQuestion(p, Q((object)head), options, ["מתחילים", "בהצלחה"]);
        }
        if (status == "Finished") return Yemot.Bye([$"כבר סיימתם את המשחק", $"עניתם נכון על {head.Score} מתוך {head.Total}", Thanks]);
        if (status == "Closed") return ClosedBye();

        // באמצע המשחק: האם הוקשה תשובה לשאלה הנוכחית?
        int pos = (int)head.Position;
        var before = new List<string>();
        if (CallKey(p) is { } key && cache.TryGetValue(key, out int asked) && asked < pos)
            before.Add("הזמן לשאלה הקודמת נגמר");

        var digit = Get(p, $"a{pos}");
        if (digit is null) return AskQuestion(p, Q((object)head), options, before);

        dynamic result;
        if (int.TryParse(digit, out var d) && d >= 1 && d <= options.Count)
            result = await game.SubmitAnswerAsync(guest.GuestId, (int)options[d - 1].OptionId);
        else
        {
            // לא הוקש כלום: אם הזמן באמת נגמר, ממשיכים; אחרת שואלים שוב
            result = await game.TimeoutAsync(guest.GuestId);
            if ((string)result.Status == "TooEarly")
                return AskQuestion(p, Q((object)head), options, ["לא שמענו הקשה"], repeat: true);
        }
        if ((string)result.Status != "OK")
        {
            (head, options) = await game.NextQuestionAsync(guest.GuestId);
            return (string)head.Status == "InProgress" ? AskQuestion(p, Q((object)head), options, []) : Yemot.Bye([Thanks]);
        }

        List<string> feedback = Feedback(result, options);
        if ((bool)result.IsFinished)
        {
            if (CallKey(p) is { } done) cache.Remove(done);
            return Yemot.Bye([.. feedback, "סיימתם את המשחק",
                $"עניתם נכון על {result.Score} מתוך {result.Total}", "התוצאה נכנסה ללוח של המשפחה", Thanks]);
        }
        (head, options) = await game.NextQuestionAsync(guest.GuestId);
        if ((string)head.Status != "InProgress") return Yemot.Bye([.. feedback, Thanks]);
        return AskQuestion(p, Q((object)head), options, feedback);
    }

    /// <summary>
    /// הגמר המוזיקלי. null = אין גמר פעיל עכשיו (ממשיכים למשחק הרגיל).
    /// בין השלבים מחכים על הקו (משתנה mw שנשאל כל פעם מחדש) ובודקים שוב; הודעה ארוכה נשמעת פעם אחת לכל שלב.
    /// </summary>
    async Task<string?> FinaleAsync(IReadOnlyDictionary<string, string> p, GuestDto guest)
    {
        var live = await music.LiveAsync(guest.GuestId);
        var s = live.State;
        if (!s.Enabled || s.Phase == MusicPhases.Idle) return null;

        if (s.Phase == MusicPhases.Intro)
            return Wait(p, $"i{s.Seq}", ["הגמר המוזיקלי, פסקול חייו של אבא", "הקשיבו למנגינה באולם, ותענו מכאן",
                $"תשובה נכונה שווה {s.Multiplier} נקודות", "הישארו על הקו"], ["הגמר מתחיל עוד רגע"], wait: 6);

        var qid = s.QuestionId!.Value;
        if (s.Phase == MusicPhases.Revealed)
        {
            var said = new List<string>();
            if (s.MyOptionId is not null)
            {
                said.Add(s.MyIsCorrect == true ? $"נכון, קיבלתם {s.MyPoints} נקודות" : "לא נכון");
                if (live.Options.FirstOrDefault(o => o.OptionId == s.CorrectOptionId) is { } correct) said.Add($"התשובה הנכונה, {correct.Body}");
                if (!string.IsNullOrWhiteSpace(s.Fact)) said.Add(s.Fact);
                said.Add($"בגמר צברתם {s.MyMusicScore} נקודות");
            }
            said.Add("ממתינים לשאלה הבאה");
            return Wait(p, $"r{s.Seq}", said, ["ממתינים לשאלה הבאה"], wait: 8);
        }

        // שאלה פתוחה
        if (s.MyOptionId is not null)
            return Wait(p, $"a{s.Seq}", ["התשובה נקלטה", "התוצאה תוצג באולם"], ["ממתינים לתשובה"], wait: 6);
        if (!s.IsOpen)
            return Wait(p, $"q{s.Seq}", ["שאלת הגמר", "המנגינה מתנגנת באולם", "התשובות ייפתחו עוד רגע"], ["עוד רגע"], wait: 2);

        var before = new List<string>();
        if (Get(p, $"m{qid}") is { } digit)
        {
            if (int.TryParse(digit, out var d) && d >= 1 && d <= live.Options.Count)
            {
                var status = await music.AnswerAsync(guest.GuestId, qid, live.Options[d - 1].OptionId, viaPhone: true);
                if (status is "OK" or "AlreadyAnswered")
                    return Wait(p, $"a{s.Seq}", ["התשובה נקלטה", "התוצאה תוצג באולם"], ["ממתינים לתשובה"], wait: 6);
                if (status == "Closed")
                    return Wait(p, $"c{s.Seq}", ["הזמן נגמר"], ["ממתינים לתשובה"], wait: 6);
            }
            before.Add("לא שמענו הקשה");
        }
        else before.AddRange([$"שאלת הגמר {s.Position} מתוך {s.QuestionCount}", s.Body ?? ""]);
        for (var i = 0; i < live.Options.Count; i++) before.Add($"{i + 1}, {live.Options[i].Body}");
        before.Add("הקישו את מספר התשובה");
        var digits = string.Concat(Enumerable.Range(1, live.Options.Count));
        return Yemot.Read(before, $"m{qid}", min: 1, max: 1, wait: WaitSec, digits: digits);
    }

    /// <summary>המתנה על הקו: first נשמע פעם אחת לכל מפתח (שלב), ואחר כך רק again. אחרי wait שניות ימות פונה שוב</summary>
    string Wait(IReadOnlyDictionary<string, string> p, string once, List<string> first, List<string> again, int wait)
    {
        var parts = again;
        if (CallKey(p) is { } key)
        {
            var k = $"{key}:m:{once}";
            if (!cache.TryGetValue(k, out _)) { cache.Set(k, true, TimeSpan.FromHours(1)); parts = first; }
        }
        else parts = first;
        return Yemot.Read(parts, "mw", min: 1, max: 1, wait: wait, digits: "1");
    }

    /// <summary>לפי המספר שממנו מתקשרים; אם לא מוכר, מבקשים להקיש את מספר הטלפון של המוזמן (עד 3 פעמים)</summary>
    async Task<(GuestDto? Guest, string? Ask)> IdentifyAsync(IReadOnlyDictionary<string, string> p)
    {
        var caller = Get(p, "ApiPhone");
        if (!string.IsNullOrEmpty(caller) && await auth.LoginByPhoneAsync(caller) is { } byCaller) return (byCaller, null);

        // הניסיון האחרון שהוקש (ph1, ph2, ph3)
        var tries = Enumerable.Range(1, PhoneTries).LastOrDefault(i => Get(p, $"ph{i}") is not null);
        if (tries > 0 && await auth.LoginByPhoneAsync(Get(p, $"ph{tries}")!) is { } typed) return (typed, null);

        if (tries >= PhoneTries)
            return (null, Yemot.Bye(["המספר לא נמצא ברשימת המוזמנים", "אפשר לפנות למשפחה", Thanks]));
        string[] text = tries == 0
            ? ["שלום", "ברוכים הבאים למשחק של אבא", "לא זיהינו את המספר שממנו התקשרתם",
               "הקישו את מספר הטלפון שלכם, כמו שמסרתם למשפחה, ובסופו סולמית"]
            : ["המספר לא נמצא ברשימה", "נסו שוב", "הקישו את מספר הטלפון ובסופו סולמית"];
        return (null, Yemot.Read(text, $"ph{tries + 1}", min: 9, max: 10, wait: 15, digits: "0123456789"));
    }

    async Task<string> IntroAsync(GuestDto guest)
    {
        dynamic c = await settings.GetPublicConfigAsync();
        if (!(bool)c.IsOpen) return ClosedBye();
        var first = guest.FullName.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? "";
        return Yemot.Read([
            $"שלום {first}",
            $"ברוכים הבאים למשחק, {c.FactsLabelCount} דברים שלא ידעתם על אבא",
            $"במשחק {c.QuestionCount} שאלות",
            "אחרי כל שאלה תשמעו את התשובות, והקישו את מספר התשובה הנכונה",
            "אפשר להקיש כבר באמצע ההקראה",
            "כדי להתחיל, הקישו 1",
        ], "go", min: 1, max: 1, wait: 15, digits: "1");
    }

    record struct Question(int Position, int Total, string Body);
    static Question Q(object o) { dynamic h = o; return new((int)h.Position, (int)h.Total, (string)h.Body); }

    string AskQuestion(IReadOnlyDictionary<string, string> p, Question q, List<dynamic> options, List<string> before, bool repeat = false)
    {
        var pos = q.Position;
        if (CallKey(p) is { } key) cache.Set(key, pos, TimeSpan.FromHours(1));
        var parts = new List<string>(before);
        if (!repeat)
        {
            parts.Add($"שאלה {pos} מתוך {q.Total}");
            parts.Add(q.Body);
        }
        for (var i = 0; i < options.Count; i++) parts.Add($"{i + 1}, {options[i].Body}");
        parts.Add("הקישו את מספר התשובה");
        var digits = string.Concat(Enumerable.Range(1, options.Count));
        return Yemot.Read(parts, $"a{pos}", min: 1, max: 1, wait: WaitSec, digits: digits);
    }

    static List<string> Feedback(dynamic r, List<dynamic> options)
    {
        var parts = new List<string>();
        if ((bool)r.IsCorrect) parts.Add("נכון");
        else
        {
            parts.Add((bool)r.TimedOut ? "הזמן נגמר" : "לא נכון");
            int? correctId = r.CorrectOptionId;
            var correct = options.FirstOrDefault(o => (int)o.OptionId == correctId);
            if (correct is not null) parts.Add($"התשובה הנכונה, {correct.Body}");
        }
        string? fact = r.Fact;
        if (!string.IsNullOrWhiteSpace(fact)) parts.Add($"ידעתם, {fact}");
        return parts;
    }

    static string ClosedBye() => Yemot.Bye(["המשחק סגור כרגע", "נסו שוב מאוחר יותר", Thanks]);

    static string? CallKey(IReadOnlyDictionary<string, string> p) => Get(p, "ApiCallId") is { } id ? $"ivr:{id}" : null;

    static string? Get(IReadOnlyDictionary<string, string> p, string key) =>
        p.TryGetValue(key, out var v) && !string.IsNullOrWhiteSpace(v) ? v.Trim() : null;
}
