using EinTova.Models.Music;

namespace EinTova.Business.Music;

/// <summary>
/// מה שהמסך יודע על הגמר כרגע (בזיכרון, נטען מה־DB): המצב החי, והסיכום אחרי החשיפה.
/// מקור האמת הוא MusicLive ב־DB, כך שאחרי הפעלה מחדש של השרת שום דבר לא הולך לאיבוד.
/// </summary>
public sealed class MusicState
{
    readonly object gate = new();
    MusicLive? screen;
    MusicStats? stats;
    int? statsFor;
    int answered;

    /// <summary>פעולות הגמר (שלט, טיימר) אחת בכל פעם</summary>
    public SemaphoreSlim Gate { get; } = new(1, 1);

    public MusicLive? Screen { get { lock (gate) return screen; } }

    /// <summary>שאלה פתוחה: הטיימר בודק פתיחה, מונה מענים וחשיפה אוטומטית</summary>
    public bool Asking { get { lock (gate) return screen?.State.Phase == MusicPhases.Asking; } }

    public void SetScreen(MusicLive live)
    {
        lock (gate)
        {
            screen = live;
            if (statsFor != live.State.QuestionId || live.State.Phase != MusicPhases.Revealed) { stats = null; statsFor = null; }
        }
    }

    public void SetStats(int questionId, MusicStats s) { lock (gate) { stats = s; statsFor = questionId; } }

    /// <summary>מענה חדש: הטיימר יעדכן את המונה במסך</summary>
    public void Answered() => Interlocked.Increment(ref answered);
    public bool TakeAnswered() => Interlocked.Exchange(ref answered, 0) > 0;

    /// <summary>למסך: המצב, התשובות (רק מרגע הפתיחה), והסיכום אחרי החשיפה. null = עוד לא נטען</summary>
    public object? Payload()
    {
        lock (gate)
        {
            if (screen is null) return null;
            var s = screen.State;
            return new
            {
                s.Enabled, s.Phase, s.Seq, s.PhaseAt, s.ServerNow, s.QuestionId, s.Position, s.QuestionCount,
                s.Body, s.ImageUrl, s.Multiplier, s.IsFinale, s.LimitSec, s.OpensAt, s.ClosesAt, s.RevealAt, s.HoldMs,
                s.IsOpen, s.Answered, s.CorrectOptionId, s.Fact,
                options = screen.Options,
                stats,
            };
        }
    }
}
