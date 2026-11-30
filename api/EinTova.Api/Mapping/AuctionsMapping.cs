using System.Security.Claims;
using System.Text.Json.Nodes;
using EinTova.Api.Application;
using EinTova.Business.Auth;
using EinTova.Business.Points;
using EinTova.Models.Points;

namespace EinTova.Api.Mapping;

/// <summary>
/// נקודות, שלב ג׳: מכירה פומבית והגרלות (מוזמן, כל אחת מאחורי הדגל שלה), וניהול: מכירות, הגרלות,
/// אלבום ברכות (ZIP) ונתוני המסך. הצעה וקניית כרטיסים מקבלות Idempotency-Key.
/// </summary>
public static class AuctionsMapping
{
    const string KeyHeader = "Idempotency-Key";

    public static void MapAuctionsEndpoints(this WebApplication app)
    {
        var auction = app.MapGroup("/api/auction").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.AuctionsEnabled);
        auction.MapGet("", async (ClaimsPrincipal u, IAuctionsService svc) =>
            await svc.CurrentAuctionAsync(TokenService.GuestId(u)) is { } a ? Results.Ok((object)a) : Results.NoContent());
        auction.MapPost("/{id:int}/bid", async (int id, BidRequest r, HttpRequest req, ClaimsPrincipal u, IAuctionsService svc) =>
            Key(req) is { } key
                ? PointsFeature.FromStatus(await svc.BidAsync(TokenService.GuestId(u), id, r.Amount, key))
                : MappingResults.Error(400, "BadKey", "חסר מפתח פעולה"))
            .RequireRateLimiting(RateLimits.GuestWrite);

        var raffles = app.MapGroup("/api/raffles").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.RafflesEnabled);
        raffles.MapGet("", async (ClaimsPrincipal u, IAuctionsService svc) => Results.Ok(await svc.RafflesAsync(TokenService.GuestId(u))));
        raffles.MapPost("/{id:int}/tickets", async (int id, BuyTicketsRequest r, HttpRequest req, ClaimsPrincipal u, IAuctionsService svc) =>
            Key(req) is { } key
                ? PointsFeature.FromStatus(await svc.BuyTicketsAsync(TokenService.GuestId(u), id, r.Count, key))
                : MappingResults.Error(400, "BadKey", "חסר מפתח פעולה"))
            .RequireRateLimiting(RateLimits.GuestWrite);

        // ---------- ניהול ----------
        var admin = app.MapGroup("/api/admin").RequireAuthorization(AuthPolicies.Admin);
        static string Name(ClaimsPrincipal u) => TokenService.AdminName(u);

        admin.MapGet("/auctions", async (IAuctionsAdminService svc) => Results.Ok(await svc.AuctionsAsync()));
        admin.MapPost("/auctions", async (JsonObject body, ClaimsPrincipal u, IAuctionsAdminService svc) =>
            PointsFeature.FromStatus(await svc.SaveAuctionAsync(body, Name(u))));
        admin.MapPut("/auctions/{id:int}", async (int id, JsonObject body, ClaimsPrincipal u, IAuctionsAdminService svc) =>
        {
            body["auctionId"] = id;
            return PointsFeature.FromStatus(await svc.SaveAuctionAsync(body, Name(u)));
        });
        admin.MapPost("/auctions/{id:int}/open", async (int id, ClaimsPrincipal u, IAuctionsAdminService svc) =>
            PointsFeature.FromStatus(await svc.OpenAuctionAsync(id, Name(u))));
        admin.MapPost("/auctions/{id:int}/close", async (int id, ClaimsPrincipal u, IAuctionsAdminService svc) =>
            PointsFeature.FromStatus(await svc.CloseAuctionAsync(id, Name(u))));
        admin.MapPost("/auctions/{id:int}/cancel", async (int id, ClaimsPrincipal u, IAuctionsAdminService svc) =>
            PointsFeature.FromStatus(await svc.CancelAuctionAsync(id, Name(u))));

        admin.MapGet("/raffles", async (IAuctionsAdminService svc) => Results.Ok(await svc.RafflesAsync()));
        admin.MapPost("/raffles", async (JsonObject body, ClaimsPrincipal u, IAuctionsAdminService svc) =>
            PointsFeature.FromStatus(await svc.SaveRaffleAsync(body, Name(u))));
        admin.MapPut("/raffles/{id:int}", async (int id, JsonObject body, ClaimsPrincipal u, IAuctionsAdminService svc) =>
        {
            body["raffleId"] = id;
            return PointsFeature.FromStatus(await svc.SaveRaffleAsync(body, Name(u)));
        });
        admin.MapPost("/raffles/{id:int}/open", async (int id, ClaimsPrincipal u, IAuctionsAdminService svc) =>
            PointsFeature.FromStatus(await svc.OpenRaffleAsync(id, Name(u))));
        admin.MapPost("/raffles/{id:int}/draw", async (int id, ClaimsPrincipal u, IAuctionsAdminService svc) =>
        {
            var res = await svc.DrawRaffleAsync(id, Name(u));
            return res.Status == "OK" ? Results.Ok(res) : Results.BadRequest(res);
        });
        admin.MapPost("/raffles/{id:int}/cancel", async (int id, ClaimsPrincipal u, IAuctionsAdminService svc) =>
            PointsFeature.FromStatus(await svc.CancelRaffleAsync(id, Name(u))));

        // אלבום ברכות לאבא: כל מה שאושר ופורסם ל"אלבום", כ־ZIP (index.html + קבצים)
        admin.MapGet("/album.zip", async (IAuctionsAdminService svc) =>
            Results.File(await svc.AlbumZipAsync(), "application/zip", $"album-aba-{DateTime.UtcNow:yyyyMMdd}.zip"));

        admin.MapGet("/show/stage", async (IAuctionsAdminService svc) => Results.Ok(await svc.StageAsync()));
    }

    static string? Key(HttpRequest req) => req.Headers[KeyHeader].ToString() is { Length: >= 8 and <= 80 } k ? k : null;
}
