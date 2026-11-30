using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace EinTova.Business.Music;

/// <summary>
/// כל חצי שנייה, רק כששאלת גמר פתוחה: מודיע כשהתשובות נפתחות, מעדכן במסך כמה ענו, וחושף כשהזמן נגמר.
/// בהפעלה טוען את המצב מה־DB (כך ששאלה פתוחה ממשיכה גם אחרי הפעלה מחדש של השרת).
/// </summary>
internal sealed class MusicTicker(IServiceScopeFactory scopes, MusicState state, ILogger<MusicTicker> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(500));
        while (await timer.WaitForNextTickAsync(stop))
        {
            if (state.Screen is not null && !state.Asking) continue;
            try
            {
                using var scope = scopes.CreateScope();
                await scope.ServiceProvider.GetRequiredService<IMusicAdminService>().TickAsync();
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "Music tick failed");
                await Task.Delay(TimeSpan.FromSeconds(10), stop); // DB לא זמין: לא להציף את היומן
            }
        }
    }
}
