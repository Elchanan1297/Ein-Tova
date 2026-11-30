namespace EinTova.Business.Music;

/// <summary>"הגמר השתנה" לכל הטלפונים (בלי פרטים: הטלפון מושך את המצב שלו). המימוש ב־Api (StateHub)</summary>
public interface IMusicNotifier
{
    Task ChangedAsync(int seq, CancellationToken ct = default);
}
