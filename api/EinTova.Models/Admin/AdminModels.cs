namespace EinTova.Models.Admin;

/// <summary>שורה ברשימת השאלות. מ־029: סוג (Choice / Audio) ושדות השמע של שאלת גמר (ריקים בשאלה רגילה)</summary>
public record QuestionRow(int QuestionId, int SortOrder, string Body, string? ImageUrl, string? Fact, int? TimeLimitSec, bool IsActive, bool InUse,
    string Kind, string? AudioUrl, decimal? ClipStartSec, decimal? ClipLenSec, int? OpenAfterSec, int? Multiplier,
    string? RevealAudioUrl, decimal? RevealStartSec, decimal? RevealLenSec, bool IsFinale);
public record OptionRow(int OptionId, int QuestionId, string Body, bool IsCorrect, int SortOrder);
public record FamilyRequest(int? FamilyId, string? Name);

/// <summary>תוצאת שמירה מפרוצדורה: Status ("OK" או קוד שגיאה) ושדה שנכשל</summary>
public record SaveResult(string Status, string? Field);

/// <summary>סוגי תוכן שהמנהל עורך באותה תבנית: רשימה / שמירה / מחיקה</summary>
public enum ContentKind { Greetings, Program, Voices }
