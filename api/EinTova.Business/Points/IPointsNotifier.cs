namespace EinTova.Business.Points;

/// <summary>
/// עדכונים חיים (ממומש ב־Api עם SignalR, /hubs/points). נקרא רק אחרי שהפרוצדורה סיימה (Commit),
/// ובלי מטען: הלקוח מושך מחדש את המצב מהשרת. שמות האירועים ב־PointsEvents.
/// </summary>
public interface IPointsNotifier
{
    Task GuestAsync(int guestId, params string[] events);
    Task AllGuestsAsync(string evt, object? payload = null);
    Task AdminsAsync(string evt);
}
