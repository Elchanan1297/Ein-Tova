namespace EinTova.Models.Music;

// הגמר המוזיקלי "פסקול חייו של אבא" (db/029). השמע מתנגן רק במסך; הטלפונים רק עונים.

/// <summary>Idle | Intro (מסך המעבר) | Asking (השאלה פתוחה; התשובות נפתחות ב־OpensAt) | Revealed</summary>
public static class MusicPhases
{
    public const string Idle = "Idle", Intro = "Intro", Asking = "Asking", Revealed = "Revealed";
}

/// <summary>usp_GetMusicLive, תוצאה 1. בלי GuestId: השדות האישיים ריקים</summary>
public class MusicLiveRow
{
    public bool Enabled { get; init; }
    public string Phase { get; init; } = MusicPhases.Idle;
    public int Seq { get; init; }
    public DateTime PhaseAt { get; init; }
    public DateTime ServerNow { get; init; }
    public int? QuestionId { get; init; }
    public long? Position { get; init; }
    public int QuestionCount { get; init; }
    public string? Body { get; init; }
    public string? ImageUrl { get; init; }
    public int Multiplier { get; init; }
    public bool IsFinale { get; init; }
    public int LimitSec { get; init; }
    public DateTime? OpensAt { get; init; }
    public DateTime? ClosesAt { get; init; }
    public int? HoldMs { get; init; }
    /// <summary>מתי לחשוף אוטומטית (סוף הזמן + מרווח, ועוד זמן לטלפון כשר אם יש שחקני טלפון)</summary>
    public DateTime? RevealAt { get; init; }
    public bool IsOpen { get; init; }
    public int Answered { get; init; }
    public int? CorrectOptionId { get; init; }
    public string? Fact { get; init; }
    public int? MyOptionId { get; init; }
    public bool? MyIsCorrect { get; init; }
    public int? MyPoints { get; init; }
    public int MyMusicScore { get; init; }
}

public record MusicOption(int OptionId, string Body);

/// <summary>המצב החי עם התשובות (התשובות רק מרגע הפתיחה)</summary>
public record MusicLive(MusicLiveRow State, List<MusicOption> Options);

/// <summary>שאלת גמר למסך ולשלט (כולל התשובה הנכונה וכל נתוני השמע)</summary>
public class MusicQuestion
{
    public int QuestionId { get; init; }
    public long Position { get; init; }
    public string Body { get; init; } = "";
    public string? ImageUrl { get; init; }
    public string? Fact { get; init; }
    public int TimeLimitSec { get; init; }
    public string AudioUrl { get; init; } = "";
    public decimal ClipStartSec { get; init; }
    public decimal ClipLenSec { get; init; }
    public int OpenAfterSec { get; init; }
    public int Multiplier { get; init; }
    public string RevealAudioUrl { get; init; } = "";
    public decimal RevealStartSec { get; init; }
    public decimal? RevealLenSec { get; init; }
    public bool IsFinale { get; init; }
    public bool Revealed { get; init; }
    public int Answered { get; init; }
    public List<MusicQuestionOption> Options { get; set; } = [];
}

public record MusicQuestionOption(int QuestionId, int OptionId, string Body, bool IsCorrect);

public record MusicStats(int Answered, int Correct, List<MusicOptionPick> Picks);
public record MusicOptionPick(int OptionId, int Picked);

/// <summary>Status + Seq של פעולת מנהל (OK, Disabled, NotFound, AlreadyRevealed, NotHoldable, NotAsking)</summary>
public class MusicCommandResult
{
    public string Status { get; init; } = "";
    public int? Seq { get; init; }
}

public record MusicSettings(bool Enabled, int DefaultMultiplier, int IvrExtraSec);

public record MusicAnswerRequest(int QuestionId, int OptionId);
public record MusicAskRequest(int QuestionId);
public record MusicVoidRequest(int QuestionId);
