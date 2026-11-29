using EinTova.DataAccess.Repositories;
using EinTova.Business.Show;
using EinTova.Models.Points;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace EinTova.Business.Points;

/// <summary>סימון "נוספו נקודות שנספרות ביעד" (אישור, בונוס, משימה אוטומטית, ביטול). בלי מטען</summary>
public sealed class GoalSignal
{
    int dirty;
    public void Touch() => Interlocked.Exchange(ref dirty, 1);
    internal bool TakeDirty() => Interlocked.Exchange(ref dirty, 0) == 1;
}

/// <summary>
/// כל 2 שניות לכל היותר, ורק אם היה שינוי: בודק אבני דרך (כל אחת נרשמת פעם אחת, גם בעומס),
/// ומעדכן את הטלפונים (goalChanged / milestone) ואת המסך באולם. לא שולחים על כל תנועה.
/// </summary>
internal sealed class GoalPulse(GoalSignal signal, PointsGate gate, IServiceScopeFactory scopes,
    IPointsNotifier points, IShowNotifier show, ILogger<GoalPulse> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(2));
        while (await timer.WaitForNextTickAsync(stop))
        {
            if (!signal.TakeDirty()) continue;
            try
            {
                if (!(await gate.GetAsync()).GoalEnabled) continue;
                using var scope = scopes.CreateScope();
                var reached = await scope.ServiceProvider.GetRequiredService<EngagementRepository>().CheckMilestonesAsync();
                await points.AllGuestsAsync(PointsEvents.GoalChanged);
                await show.PointsAsync("goal", null, stop);
                foreach (var m in reached)
                {
                    var payload = new { title = (string)m.Title, threshold = (int)m.Threshold, message = (string?)m.Message };
                    await points.AllGuestsAsync(PointsEvents.Milestone, payload);
                    await show.PointsAsync("milestone", payload, stop);
                    log.LogInformation("Goal milestone reached: {Threshold}", (int)m.Threshold);
                }
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "Goal pulse failed");
            }
        }
    }
}
