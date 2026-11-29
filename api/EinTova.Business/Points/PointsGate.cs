using EinTova.DataAccess.Repositories;
using EinTova.Models.Points;
using Microsoft.Extensions.DependencyInjection;

namespace EinTova.Business.Points;

/// <summary>
/// הדגלים של הנקודות (PointsEnabled, MissionsEnabled ...) עם מטמון של 5 שניות, כמו SaveTheDateGate.
/// כל נקודת קצה של מוזמן בודקת כאן; דגל כבוי = 404, כאילו המודול לא קיים.
/// </summary>
public sealed class PointsGate(IServiceScopeFactory scopes)
{
    static readonly TimeSpan Ttl = TimeSpan.FromSeconds(5);
    readonly SemaphoreSlim refresh = new(1, 1);
    PointsConfig current = PointsConfig.Off;
    DateTime loadedAt = DateTime.MinValue;

    public async Task<PointsConfig> GetAsync()
    {
        if (DateTime.UtcNow - loadedAt < Ttl) return current;
        await refresh.WaitAsync();
        try
        {
            if (DateTime.UtcNow - loadedAt < Ttl) return current;
            using var scope = scopes.CreateScope();
            current = await scope.ServiceProvider.GetRequiredService<PointsRepository>().GetConfigAsync();
            loadedAt = DateTime.UtcNow;
            return current;
        }
        finally
        {
            refresh.Release();
        }
    }

    /// <summary>אחרי שמירת הגדרות: הבקשה הבאה קוראת מה־DB</summary>
    public void Invalidate() => loadedAt = DateTime.MinValue;
}
