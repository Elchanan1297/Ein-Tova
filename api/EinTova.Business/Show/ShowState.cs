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
    // שקופית משלכם שמוצגת, ו־contentCue שעולה בכל שינוי בשקופיות או בקריינות (המסך טוען מחדש)
    int? slideId;
    int contentCue;
    // הגמר המוזיקלי: המצב האחרון (MusicState.Payload), נשלח למסך עם כל שינוי
    object? music;

    /// <summary>פעולות החידון (שלט, מקלדת, טיימר אוטומטי) אחת בכל פעם</summary>
    public SemaphoreSlim QuizGate { get; } = new(1, 1);

    public string Scene { get { lock (gate) return scene; } }
    public QuizRun? Quiz { get { lock (gate) return quiz; } }

    public void Set(string newScene, object? newWinner)
    {
        lock (gate) { scene = newScene; winner = newWinner; greetingId = null; wallItemId = null; slideId = null; paused = false; cue++; changedAt = DateTime.UtcNow; }
    }

    /// <summary>שקופית משלכם על המסך (קריינות / סרטון מתחילים מההתחלה)</summary>
    public void SetSlide(int id)
    {
        lock (gate) { scene = "slide"; winner = null; greetingId = null; wallItemId = null; slideId = id; paused = false; cue++; changedAt = DateTime.UtcNow; }
    }

    /// <summary>השקופיות או הקריינות השתנו בניהול</summary>
    public void ContentChanged()
    {
        lock (gate) { contentCue++; changedAt = DateTime.UtcNow; }
    }

    /// <summary>קיר התוכן, עם הגשה מסוימת קודם (null = מהחדשה)</summary>
    public void SetWall(int? submissionId)
    {
        lock (gate) { scene = "wall"; winner = null; greetingId = null; slideId = null; wallItemId = submissionId; paused = false; wallCue = ++cue; changedAt = DateTime.UtcNow; }
    }

    /// <summary>ברכה מסוימת על המסך (null = מהראשונה), מתחילה לנגן</summary>
    public void SetGreeting(int? id)
    {
        lock (gate) { scene = "greetings"; winner = null; slideId = null; greetingId = id; paused = false; greetingCue = ++cue; changedAt = DateTime.UtcNow; }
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

    /// <summary>מצב חדש לגמר המוזיקלי; showScene = לעבור גם לסצנת הגמר</summary>
    public void SetMusic(object? payload, bool showScene)
    {
        lock (gate)
        {
            music = payload;
            if (showScene && scene != "music") { scene = "music"; winner = null; greetingId = null; wallItemId = null; slideId = null; cue++; }
            changedAt = DateTime.UtcNow;
        }
    }

    /// <summary>מצב חדש לחידון; showScene = לעבור גם לסצנת החידון</summary>
    public void SetQuiz(QuizRun? run, bool showScene)
    {
        lock (gate)
        {
            quiz = run;
            if (showScene && scene != "quiz") { scene = "quiz"; winner = null; greetingId = null; slideId = null; paused = false; cue++; }
            changedAt = DateTime.UtcNow;
        }
    }

    public object Snapshot()
    {
        lock (gate) return new { scene, winner, changedAt, quiz = quiz?.ToPayload(), music, greetingId, greetingCue, paused, cue, wallItemId, wallCue, slideId, contentCue };
    }

    public int ConnectedScreens => Volatile.Read(ref screens);
    public void ScreenConnected() => Interlocked.Increment(ref screens);
    public void ScreenDisconnected() => Interlocked.Decrement(ref screens);
}
