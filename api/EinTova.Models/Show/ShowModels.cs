namespace EinTova.Models.Show;

public record SceneRequest(string Scene);

public static class Scenes
{
    public const string Welcome = "welcome", Leaderboard = "leaderboard", Greetings = "greetings", Winner = "winner", Quiz = "quiz", Stats = "stats", Opening = "opening";
    /// <summary>נקודות, שלב ב׳: מד היעד, וקיר התוכן שאושר ופורסם למסך</summary>
    public const string Goal = "goal", Wall = "wall";
    /// <summary>נקודות, שלב ג׳: מכירה פומבית והגרלה</summary>
    public const string Auction = "auction", Raffle = "raffle";
    /// <summary>שקופית משלכם (טקסט, תמונה, קריינות או סרטון). נבחרת דרך ShowSlideAsync</summary>
    public const string Slide = "slide";
    /// <summary>הגמר המוזיקלי "פסקול חייו של אבא". נשלט דרך /api/admin/show/music</summary>
    public const string Music = "music";
    public static readonly string[] All = { Welcome, Leaderboard, Greetings, Winner, Quiz, Stats, Opening, Goal, Wall, Auction, Raffle, Slide, Music };
    /// <summary>שלבים שאפשר להוסיף להם קריינות (לפתיחה יש הגדרה משלה)</summary>
    public static readonly string[] Narratable = { Welcome, Leaderboard, Greetings, Quiz, Winner, Stats, Goal, Wall, Auction, Raffle, Music };
}

/// <summary>שאלה בחידון של המצגת, עם התשובות והנכונה (רק בשרת; המסך מקבל את הנכונה רק בחשיפה)</summary>
public record ShowQuizQuestion(int QuestionId, string Body, string? ImageUrl, string? Fact, int TimeLimitSec)
{
    public List<ShowQuizOption> Options { get; init; } = [];
}

public record ShowQuizOption(int QuestionId, int OptionId, string Body, bool IsCorrect);

public record ShowQuizStats(int Answered, int Correct);

public record QuizAutoRequest(bool On);

/// <summary>ברכה מסוימת על המסך. null = מהראשונה</summary>
public record ShowGreetingRequest(int? GreetingId);

/// <summary>הקריינות בפתיחה או הסרטון בברכות: play | pause | restart</summary>
public record ShowMediaRequest(string Action);

/// <summary>פתיחת האירוע: קובץ קריינות, כותרת, ושורות (מופרדות בשורה חדשה)</summary>
public record ShowOpening(string? AudioUrl, string Title, string? Lines);

public record ShowOpeningRequest(string? AudioUrl, string? Title, string? Lines);

/// <summary>קריינות לשלב במצגת, וכתובית (לא חובה)</summary>
public record ShowNarration(string SceneKey, string AudioUrl, string? Caption);

/// <summary>AudioUrl ריק = הסרת הקריינות של השלב</summary>
public record ShowNarrationRequest(string? AudioUrl, string? Caption);

/// <summary>שקופית משלכם: כותרת, טקסט, תמונה, קריינות, או סרטון (קליפ)</summary>
public record ShowSlide(int SlideId, int SortOrder, string Title, string? Body, string? ImageUrl, string? AudioUrl, string? VideoUrl, bool IsActive);

public record ShowSlideRequest(int? SlideId, string? Title, string? Body, string? ImageUrl, string? AudioUrl, string? VideoUrl, bool? IsActive);

public record ShowSlideSelect(int SlideId);

public record SaveIdResult(string Status, string? Field, int? Id);
