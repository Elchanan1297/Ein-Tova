using EinTova.Business.Show;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Admin;
using EinTova.Models.Music;
using EinTova.Models.Show;

namespace EinTova.Business.Music;

/// <summary>
/// הגמר מצד המנהל (השלט במצגת). כל פעולה משנה את MusicLive ב־DB, טוענת את המצב מחדש,
/// ושולחת אותו למסך (ShowHub) ולטלפונים ("השתנה", והם מושכים). השמע עצמו נשלט דרך ShowState.Media.
/// </summary>
public interface IMusicAdminService
{
    Task<MusicSettings> GetSettingsAsync();
    Task<SaveResult> SaveSettingsAsync(MusicSettings s);
    /// <summary>השאלות המוכנות לגמר, עם השמע והתשובה הנכונה (למסך ולשלט)</summary>
    Task<List<MusicQuestion>> QuestionsAsync();
    /// <summary>המצב הנוכחי במסך (ועובר לסצנת הגמר)</summary>
    Task<MusicCommand> ShowAsync();
    Task<MusicCommand> IntroAsync();
    Task<MusicCommand> AskAsync(int questionId);
    /// <summary>השאלה הבאה שעוד לא נחשפה. NoMore = אין</summary>
    Task<MusicCommand> NextAsync();
    /// <summary>עצירת השמע, ואם התשובות עוד לא נפתחו, גם השעון</summary>
    Task<MusicCommand> PauseAsync();
    Task<MusicCommand> ResumeAsync();
    /// <summary>הקטע מההתחלה (השעון לא משתנה)</summary>
    Task<MusicCommand> ReplayAsync();
    Task<MusicCommand> RevealAsync();
    /// <summary>שאלה תקולה: מבטלים את התשובות שלה וממשיכים לבאה</summary>
    Task<MusicCommand> SkipAsync();
    Task<MusicCommand> VoidAsync(int questionId);
    Task<MusicCommand> EndAsync();
    /// <summary>מהטיימר ברקע: פתיחת התשובות, מונה מענים, חשיפה כשהזמן נגמר</summary>
    Task TickAsync();
}

/// <summary>Status = OK או סיבה; Snapshot = מצב המצגת אחרי הפעולה</summary>
public record MusicCommand(string Status, object Snapshot);

internal sealed class MusicAdminService(
    MusicRepository repo, MusicState music, ShowState show, IShowNotifier showNotifier, IMusicNotifier phones)
    : IMusicAdminService
{
    public Task<MusicSettings> GetSettingsAsync() => repo.GetSettingsAsync();

    public async Task<SaveResult> SaveSettingsAsync(MusicSettings s)
    {
        var res = await repo.SaveSettingsAsync(s);
        if (res.Status == "OK") await Locked(async () => { await Refresh(push: true, showScene: false); return "OK"; });
        return res;
    }

    public Task<List<MusicQuestion>> QuestionsAsync() => repo.GetQuestionsAsync();

    public Task<MusicCommand> ShowAsync() => Run(() => Task.FromResult("OK"));

    public Task<MusicCommand> IntroAsync() => Run(async () =>
    {
        var r = await repo.IntroAsync();
        if (r.Status == "OK") show.Media("restart"); // קריינות הפתיחה מההתחלה
        return r.Status;
    });

    public Task<MusicCommand> AskAsync(int questionId) => Run(() => Ask(questionId));

    public Task<MusicCommand> NextAsync() => Run(Next);

    public Task<MusicCommand> PauseAsync() => Run(async () =>
    {
        show.Media("pause");
        await repo.HoldAsync(true); // אחרי הפתיחה: NotHoldable, השעון ממשיך
        return "OK";
    });

    public Task<MusicCommand> ResumeAsync() => Run(async () =>
    {
        show.Media("play");
        await repo.HoldAsync(false);
        return "OK";
    });

    public Task<MusicCommand> ReplayAsync() => Run(() => Task.FromResult(show.Media("restart") ? "OK" : "BadValue"));

    public Task<MusicCommand> RevealAsync() => Run(Reveal);

    public Task<MusicCommand> SkipAsync() => Run(async () =>
    {
        if (music.Screen?.State is { QuestionId: { } qid, Phase: MusicPhases.Asking or MusicPhases.Revealed })
            await repo.VoidAsync(qid);
        return await Next();
    });

    public Task<MusicCommand> VoidAsync(int questionId) => Run(async () => { await repo.VoidAsync(questionId); return "OK"; });

    public Task<MusicCommand> EndAsync() => Run(async () => (await repo.EndAsync()).Status);

    public async Task TickAsync()
    {
        await music.Gate.WaitAsync();
        try
        {
            var before = music.Screen?.State;
            var live = await repo.GetLiveAsync(null);
            var s = live.State;
            if (s.Phase == MusicPhases.Asking && s.RevealAt is { } at && s.ServerNow >= at)
            {
                await Reveal();
                await Refresh(push: true, showScene: false);
                return;
            }
            music.SetScreen(live);
            var changed = before is null || before.Seq != s.Seq || before.IsOpen != s.IsOpen;
            var counted = music.TakeAnswered() || before?.Answered != s.Answered;
            if (changed) await PushAll(showScene: false);
            else if (counted) await PushShow(showScene: false);
        }
        finally { music.Gate.Release(); }
    }

    async Task<string> Ask(int questionId)
    {
        var r = await repo.AskAsync(questionId);
        if (r.Status == "OK") show.Media("restart"); // הקטע מתחיל מההתחלה
        return r.Status;
    }

    async Task<string> Next()
    {
        var questions = await repo.GetQuestionsAsync();
        var current = music.Screen?.State;
        var after = current?.QuestionId is null ? 0 : current.Position ?? 0;
        var next = questions.Where(q => !q.Revealed && q.QuestionId != current?.QuestionId).OrderBy(q => q.Position)
            .FirstOrDefault(q => q.Position > after)
            ?? questions.Where(q => !q.Revealed && q.QuestionId != current?.QuestionId).OrderBy(q => q.Position).FirstOrDefault();
        return next is null ? "NoMore" : await Ask(next.QuestionId);
    }

    async Task<string> Reveal()
    {
        var r = await repo.RevealAsync();
        if (r.Status != "OK") return r.Status;
        show.Media("play"); // המשך השיר אחרי החשיפה
        if (music.Screen?.State.QuestionId is { } qid)
        {
            try { music.SetStats(qid, await repo.GetStatsAsync(qid)); }
            catch { /* בלי סיכום החשיפה עדיין עובדת */ }
        }
        return "OK";
    }

    /// <summary>פעולת מנהל: תחת נעילה, ואחריה המצב החדש למסך (שעובר לסצנת הגמר) ולטלפונים</summary>
    async Task<MusicCommand> Run(Func<Task<string>> action) =>
        await Locked(async () =>
        {
            var status = await action();
            await Refresh(push: true, showScene: true);
            return status;
        });

    async Task<MusicCommand> Locked(Func<Task<string>> action)
    {
        await music.Gate.WaitAsync();
        try { return new MusicCommand(await action(), show.Snapshot()); }
        finally { music.Gate.Release(); }
    }

    async Task Refresh(bool push, bool showScene)
    {
        // אחרי חשיפה: הסיכום נשמר ב־SetStats לפני הטעינה, ו־SetScreen משאיר אותו לאותה שאלה
        music.SetScreen(await repo.GetLiveAsync(null));
        if (push) await PushAll(showScene);
    }

    async Task PushAll(bool showScene)
    {
        await PushShow(showScene);
        if (music.Screen?.State.Seq is { } seq) await phones.ChangedAsync(seq);
    }

    async Task PushShow(bool showScene)
    {
        show.SetMusic(music.Payload(), showScene);
        await showNotifier.StateAsync(show.Snapshot());
    }
}
