using EinTova.Business.Auth;
using EinTova.Business.Points;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.SignalR;

namespace EinTova.Api.Hubs;

/// <summary>
/// נקודות ומשימות בזמן אמת. מוזמן נכנס לקבוצה g:{gid}, מנהל לקבוצה admins.
/// אירועים בלי מטען (PointsEvents): הלקוח מושך מחדש, וגם בכל חיבור מחדש ובגיבוי כל 25 שניות.
/// </summary>
[Authorize]
public sealed class PointsHub : Hub
{
    public const string Admins = "admins";
    public const string AllGuests = "guests";
    public static string Guest(int gid) => $"g:{gid}";

    public override async Task OnConnectedAsync()
    {
        var user = Context.User!;
        if (user.HasClaim(TokenService.RoleClaim, TokenService.AdminRole))
            await Groups.AddToGroupAsync(Context.ConnectionId, Admins);
        if (user.FindFirst(TokenService.GuestClaim)?.Value is { } gid && int.TryParse(gid, out var id))
        {
            await Groups.AddToGroupAsync(Context.ConnectionId, Guest(id));
            await Groups.AddToGroupAsync(Context.ConnectionId, AllGuests);
        }
        await base.OnConnectedAsync();
    }
}

public sealed class HubPointsNotifier(IHubContext<PointsHub> hub, ILogger<HubPointsNotifier> log) : IPointsNotifier
{
    public async Task GuestAsync(int guestId, params string[] events)
    {
        foreach (var e in events) await Send(hub.Clients.Group(PointsHub.Guest(guestId)), e);
    }

    public Task AllGuestsAsync(string evt, object? payload = null) => Send(hub.Clients.Group(PointsHub.AllGuests), evt, payload);

    public Task AdminsAsync(string evt) => Send(hub.Clients.Group(PointsHub.Admins), evt);

    /// <summary>עדכון חי הוא תוספת: כישלון בשליחה לא מפיל את הפעולה (הלקוח מושך גם בגיבוי)</summary>
    async Task Send(IClientProxy target, string evt, object? payload = null)
    {
        try { await (payload is null ? target.SendAsync(evt) : target.SendAsync(evt, payload)); }
        catch (Exception e) { log.LogWarning(e, "Points push {Event} failed", evt); }
    }
}
