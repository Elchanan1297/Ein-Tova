namespace EinTova.Models.Points;

/// <summary>הדגלים וההגדרות הציבוריות של הנקודות (usp_GetPointsConfig)</summary>
public record PointsConfig(
    bool PointsEnabled, bool MissionsEnabled, bool LeaderboardEnabled, string CurrencyName, bool Paused,
    bool RewardsEnabled = false, bool GiftsEnabled = false, bool GoalEnabled = false, bool FlashEnabled = false,
    int GiftMin = 10, int GiftMax = 500, bool GiftAllowAnonymous = false,
    bool AuctionsEnabled = false, bool RafflesEnabled = false)
{
    public static readonly PointsConfig Off = new(false, false, false, "נקודות טובות", false);
}

/// <summary>קובץ שהמוזמן צירף להגשה (אחרי עיבוד בשרת)</summary>
public record SubmissionMedia(string Kind, string Key, string ContentType);

/// <summary>תוכן הגשה מהטופס. הקובץ (אם יש) מגיע בנפרד</summary>
public record SubmissionInput(string? Text, byte[]? File, string? FileName, string? FileContentType);

public record MarkReadRequest(int? UpToId);

// ---------- מנהל ----------
public record DecideRequest(string? Note, int? Bonus, string? Visibility, string? RowVersion);
public record BulkApproveRequest(int[] Ids, string? Visibility);
public record PublishRequest(string Visibility, string? PublishAt);
public record PointsGrantRequest(int GuestId, string Kind, int Amount, string? Reason, string? Key);
public record ReverseRequest(int TxnId, string? Reason);

/// <summary>מחיקת הגשה. ReversePoints: לבטל גם את הנקודות שקיבלה (ברירת מחדל)</summary>
public record DeleteSubmissionRequest(bool ReversePoints = true);

/// <summary>תוצאת מחיקת הגשה: כמה נקודות בוטלו</summary>
public record DeleteSubmissionResult(string Status, int Reversed);

/// <summary>איפוס מלא של הנקודות. Confirm חייב להיות "RESET"</summary>
public record ResetPointsRequest(string? Confirm);
public record BroadcastRequest(string? Title, string? Body, string? Link);
public record SetFlagRequest(bool Value);

// ---------- שלב ב׳ ----------
public record GiftRequest(int ToGuestId, int Amount, string? Message, bool Anonymous);
public record NoteRequest(string? Note);
public record LaunchFlashRequest(int Minutes);
/// <summary>הגשה מסוימת על המסך (null = מהראשונה)</summary>
public record ShowWallRequest(int? SubmissionId);

// ---------- שלב ג׳ ----------
public record BidRequest(int Amount);
public record BuyTicketsRequest(int Count);
public record ForceRequest(bool Force);

/// <summary>אירועי SignalR (/hubs/points). בלי מטען: הלקוח מושך מחדש</summary>
public static class PointsEvents
{
    /// <summary>למוזמן: היתרה השתנתה</summary>
    public const string WalletChanged = "walletChanged";
    /// <summary>למוזמן: סטטוס הגשה השתנה</summary>
    public const string SubmissionChanged = "submissionChanged";
    /// <summary>למוזמן: התראה חדשה</summary>
    public const string Notification = "notification";
    /// <summary>לכולם: משימות נוספו, נפתחו או נסגרו</summary>
    public const string MissionsChanged = "missionsChanged";
    /// <summary>למנהלים: תור האישורים השתנה (גם מימושים והקדשות)</summary>
    public const string QueueChanged = "queueChanged";
    /// <summary>לכולם: מד היעד השתנה</summary>
    public const string GoalChanged = "goalChanged";
    /// <summary>לכולם: הגענו לאבן דרך (מטען: כותרת, סף, הודעה)</summary>
    public const string Milestone = "milestone";
    /// <summary>לכולם: המכירה הפומבית השתנתה (הצעה, הארכה, סגירה). הלקוח מושך מחדש</summary>
    public const string AuctionChanged = "auctionChanged";
    /// <summary>לכולם: הפיד המשפחתי השתנה (פריט פורסם או הוסר)</summary>
    public const string FeedChanged = "feedChanged";
    /// <summary>לכולם: הגרלה נפתחה / הוגרלה / בוטלה</summary>
    public const string RaffleChanged = "raffleChanged";
}
