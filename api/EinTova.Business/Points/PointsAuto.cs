using EinTova.DataAccess.Repositories;
using EinTova.Models.Points;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace EinTova.Business.Points;

/// <summary>אירועים מהמשחק הקיים (התחלה / סיום) שמזכים במשימות אוטומטיות</summary>
public static class GameEvents
{
    public const string GameStarted = "GameStarted";
    public const string GameFinished = "GameFinished";
    /// <summary>תשובה נכונה ראשונה (פעם אחת למוזמן לכל משימה)</summary>
    public const string CorrectAnswer = "CorrectAnswer";
}

/// <summary>
/// חיבור המשחק לנקודות, בלי לגעת בלוגיקת המשחק: נקרא אחרי שהפרוצדורה של המשחק סיימה.
/// כישלון כאן לא מפיל את תשובת המשחק (נרשם ביומן), ו־PointsAutoSync משלים אחר כך.
/// </summary>
public interface IPointsAutoService
{
    Task OnGameEventAsync(string gameEvent, int guestId);
}

internal sealed class PointsAutoService(PointsRepository repo, PointsGate gate, IPointsNotifier notifier, GoalSignal goal, ILogger<PointsAutoService> log) : IPointsAutoService
{
    public async Task OnGameEventAsync(string gameEvent, int guestId)
    {
        try
        {
            var cfg = await gate.GetAsync();
            if (!cfg.MissionsEnabled) return;
            var granted = await repo.GrantAutoAsync(gameEvent, guestId);
            if (granted.Count > 0)
            {
                await notifier.GuestAsync(guestId, PointsEvents.WalletChanged, PointsEvents.Notification);
                goal.Touch();
            }
        }
        catch (Exception e)
        {
            log.LogWarning(e, "Auto points for {Event} failed (guest {GuestId}); the sync job will retry", gameEvent, guestId);
        }
    }
}

/// <summary>
/// רשת ביטחון, כל דקה: מי שהתחיל, ענה נכון או סיים משחק (גם בטלפון כשר) ולא קיבל את הנקודות האוטומטיות.
/// המפתח לפי מוזמן ומשימה, כך שאין זיכוי כפול גם אם המשחק אופס ושוחק שוב.
/// </summary>
internal sealed class PointsAutoSync(IServiceScopeFactory scopes, PointsGate gate, IPointsNotifier notifier, GoalSignal goal, ILogger<PointsAutoSync> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(60));
        while (await timer.WaitForNextTickAsync(stop))
        {
            try
            {
                if (!(await gate.GetAsync()).MissionsEnabled) continue;
                using var scope = scopes.CreateScope();
                var granted = await scope.ServiceProvider.GetRequiredService<PointsRepository>().SyncAutoAsync();
                foreach (var gid in granted.Select(g => g.GuestId).Distinct())
                    await notifier.GuestAsync(gid, PointsEvents.WalletChanged, PointsEvents.Notification);
                if (granted.Count > 0)
                {
                    goal.Touch();
                    log.LogInformation("Points sync granted {Count} auto missions", granted.Count);
                }
                // משימה עם שעת פתיחה שהגיעה: ההתראה יוצאת כאן
                if (await scope.ServiceProvider.GetRequiredService<PointsRepository>().AnnounceMissionsAsync() > 0)
                    await notifier.AllGuestsAsync(PointsEvents.Notification);
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "Points sync failed");
            }
        }
    }
}
