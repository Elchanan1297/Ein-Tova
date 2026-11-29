namespace EinTova.Models.Show;

public record SceneRequest(string Scene);

public static class Scenes
{
    public const string Welcome = "welcome", Leaderboard = "leaderboard", Greetings = "greetings", Winner = "winner", Quiz = "quiz", Stats = "stats", Opening = "opening";
    /// <summary>נקודות, שלב ב׳: מד היעד, וקיר התוכן שאושר ופורסם למסך</summary>
    public const string Goal = "goal", Wall = "wall";
    public static readonly string[] All = { Welcome, Leaderboard, Greetings, Winner, Quiz, Stats, Opening, Goal, Wall };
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
