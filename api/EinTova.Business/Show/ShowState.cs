namespace EinTova.Business.Show;

/// <summary>מה מוצג כרגע במסך הגדול, מצב החידון, וכמה מסכים מחוברים (בזיכרון: שרת אחד)</summary>
public sealed class ShowState
{
    readonly object gate = new();
    string scene = "welcome";
    object? winner;
    QuizRun? quiz;
    DateTime changedAt = DateTime.UtcNow;
    int screens;
    // נגינה (קריינות הפתיחה / סרטון ברכה): cue עולה בכל התחלה מחדש, paused = עצירה
    int? greetingId;
    bool paused;
    int cue, greetingCue;
    // קיר התוכן: הגשה שנבחרה ("הצג עכשיו"), וה־cue של הבחירה
    int? wallItemId;
    int wallCue;

    /// <summary>פעולות החידון (שלט, מקלדת, טיימר אוטומטי) אחת בכל פעם</summary>
    public SemaphoreSlim QuizGate { get; } = new(1, 1);

    public string Scene { get { lock (gate) return scene; } }
    public QuizRun? Quiz { get { lock (gate) return quiz; } }

    public void Set(string newScene, object? newWinner)
    {
        lock (gate) { scene = newScene; winner = newWinner; greetingId = null; wallItemId = null; paused = false; cue++; changedAt = DateTime.UtcNow; }
    }

    /// <summary>קיר התוכן, עם הגשה מסוימת קודם (null = מהחדשה)</summary>
    public void SetWall(int? submissionId)
    {
        lock (gate) { scene = "wall"; winner = null; greetingId = null; wallItemId = submissionId; paused = false; wallCue = ++cue; changedAt = DateTime.UtcNow; }
    }

    /// <summary>ברכה מסוימת על המסך (null = מהראשונה), מתחילה לנגן</summary>
    public void SetGreeting(int? id)
    {
        lock (gate) { scene = "greetings"; winner = null; greetingId = id; paused = false; greetingCue = ++cue; changedAt = DateTime.UtcNow; }
    }

    /// <summary>play / pause / restart. false = פעולה לא מוכרת</summary>
    public bool Media(string action)
    {
        lock (gate)
        {
            switch (action)
            {
                case "play": paused = false; break;
                case "pause": paused = true; break;
                case "restart": paused = false; cue++; break;
                default: return false;
            }
            changedAt = DateTime.UtcNow;
            return true;
        }
    }

    /// <summary>מצב חדש לחידון; showScene = לעבור גם לסצנת החידון</summary>
    public void SetQuiz(QuizRun? run, bool showScene)
    {
        lock (gate)
        {
            quiz = run;
            if (showScene && scene != "quiz") { scene = "quiz"; winner = null; greetingId = null; paused = false; cue++; }
            changedAt = DateTime.UtcNow;
        }
    }

    public object Snapshot()
    {
        lock (gate) return new { scene, winner, changedAt, quiz = quiz?.ToPayload(), greetingId, greetingCue, paused, cue, wallItemId, wallCue };
    }

    public int ConnectedScreens => Volatile.Read(ref screens);
    public void ScreenConnected() => Interlocked.Increment(ref screens);
    public void ScreenDisconnected() => Interlocked.Decrement(ref screens);
}
