namespace EinTova.Infrastructure.Options;

// הגדרות מגיעות מ־appsettings (פיתוח) או ממשתני סביבה (ייצור), למשל Jwt__Key, Admin__Password.
// הבדיקות רצות בעליית השרת (ValidateOnStart): ערך חסר או ערך של פיתוח בייצור = השרת לא עולה.

public sealed class JwtOptions
{
    public const string Section = "Jwt";
    public string Key { get; set; } = "";
}

public sealed class AdminOptions
{
    public const string Section = "Admin";
    public string Password { get; set; } = "";
}

/// <summary>קבצים שהמנהל מעלה (ברכות, קולות). מוגשים ב־/media.</summary>
public sealed class MediaOptions
{
    public const string Section = "Media";
    public string Root { get; set; } = "";
}

/// <summary>תמונות "מסע בזמן". לא תחת /media: מוגשות רק בכתובת חתומה.</summary>
public sealed class PhotosOptions
{
    public const string Section = "Photos";
    public string Root { get; set; } = "";
}

/// <summary>קבצים שמוזמנים מצרפים להגשות משימה. פרטי: לא תחת /media, מוגשים רק בכתובת חתומה.</summary>
public sealed class SubmissionsOptions
{
    public const string Section = "Submissions";
    public string Root { get; set; } = "";
}

/// <summary>
/// קו הטלפון (ימות המשיח). Ivr__Key: מפתח סודי שמופיע בכתובת ששלוחת ה־API קוראת לה.
/// ריק = הקו כבוי (/api/ivr מחזיר 404).
/// </summary>
public sealed class IvrOptions
{
    public const string Section = "Ivr";
    public string Key { get; set; } = "";
}

/// <summary>
/// תובנות AI (שלב ב׳). הכול מהקונפיג, כדי להחליף ספק/מודל בלי קוד:
/// AI__Provider (gemini | fake | ריק = כבוי), AI__ApiKey (סוד, רק במשתני סביבה), AI__Model, AI__FallbackModel, AI__BaseUrl.
/// </summary>
public sealed class AiOptions
{
    public const string Section = "AI";
    public string Provider { get; set; } = "";
    public string ApiKey { get; set; } = "";
    public string Model { get; set; } = "";
    public string FallbackModel { get; set; } = "";
    public string BaseUrl { get; set; } = "https://generativelanguage.googleapis.com/v1beta";
    public int TimeoutSec { get; set; } = 20;
    /// <summary>כמה המודל "חושב" לפני התשובה (Gemini 3: minimal/low/medium/high). נמוך = מהיר. ריק = ברירת המחדל של המודל</summary>
    public string ThinkingLevel { get; set; } = "low";
}

/// <summary>ערכי פיתוח שאסור שיגיעו לייצור</summary>
public static class DevDefaults
{
    public const string JwtKey = "dev-only-change-me-please-0123456789abcdef";
    public const string AdminPassword = "dev-admin";
}
