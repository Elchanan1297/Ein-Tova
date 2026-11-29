using System.Security.Claims;
using System.Text.Json.Nodes;
using EinTova.Api.Application;
using EinTova.Business.Auth;
using EinTova.Business.Points;
using EinTova.Business.Show;
using EinTova.Models.Points;

namespace EinTova.Api.Mapping;

/// <summary>
/// נקודות, שלב ב׳: חנות תגמולים, מתנות ויעד (מוזמן, כל אחד מאחורי הדגל שלו), וניהול: תגמולים, מימושים,
/// הקדשות, יעד, הפעלת בזק ונתוני המסך באולם. פעולות שמשנות נקודות מקבלות Idempotency-Key.
/// </summary>
public static class EngagementMapping
{
    const string KeyHeader = "Idempotency-Key";

    public static void MapEngagementEndpoints(this WebApplication app)
    {
        // ---------- חנות ----------
        var rewards = app.MapGroup("/api/rewards").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.RewardsEnabled);
        rewards.MapGet("", async (ClaimsPrincipal u, IEngagementService svc) => Results.Ok(await svc.RewardsAsync(TokenService.GuestId(u))));
        rewards.MapGet("/mine", async (ClaimsPrincipal u, IEngagementService svc) => Results.Ok(await svc.MyRedemptionsAsync(TokenService.GuestId(u))));
        rewards.MapPost("/{id:int}/redeem", async (int id, HttpRequest req, ClaimsPrincipal u, IEngagementService svc) =>
            Key(req) is { } key
                ? PointsFeature.FromStatus(await svc.RedeemAsync(TokenService.GuestId(u), id, key))
                : MappingResults.Error(400, "BadKey", "חסר מפתח פעולה"))
            .RequireRateLimiting(RateLimits.GuestWrite);

        // ---------- מתנות ----------
        var gifts = app.MapGroup("/api/gifts").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.GiftsEnabled);
        gifts.MapGet("/recipients", async (ClaimsPrincipal u, IEngagementService svc) => Results.Ok(await svc.GiftRecipientsAsync(TokenService.GuestId(u))));
        gifts.MapGet("/mine", async (ClaimsPrincipal u, IEngagementService svc) => Results.Ok(await svc.MyGiftsAsync(TokenService.GuestId(u))));
        gifts.MapPost("", async (GiftRequest r, HttpRequest req, ClaimsPrincipal u, IEngagementService svc) =>
            Key(req) is { } key
                ? PointsFeature.FromStatus(await svc.SendGiftAsync(TokenService.GuestId(u), r, key))
                : MappingResults.Error(400, "BadKey", "חסר מפתח פעולה"))
            .RequireRateLimiting(RateLimits.GuestWrite);

        // ---------- יעד ----------
        app.MapGroup("/api/goal").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.GoalEnabled)
            .MapGet("", async (IEngagementService svc) => Results.Ok(await svc.GoalAsync()));

        // ---------- ניהול ----------
        var admin = app.MapGroup("/api/admin").RequireAuthorization(AuthPolicies.Admin);
        static string Name(ClaimsPrincipal u) => TokenService.AdminName(u);

        admin.MapGet("/rewards", async (IEngagementAdminService svc) => Results.Ok(await svc.RewardsAsync()));
        admin.MapPost("/rewards", async (JsonObject body, ClaimsPrincipal u, IEngagementAdminService svc) =>
            PointsFeature.FromStatus(await svc.SaveRewardAsync(body, Name(u))));
        admin.MapPut("/rewards/{id:int}", async (int id, JsonObject body, ClaimsPrincipal u, IEngagementAdminService svc) =>
        {
            body["rewardId"] = id;
            return PointsFeature.FromStatus(await svc.SaveRewardAsync(body, Name(u)));
        });
        admin.MapDelete("/rewards/{id:int}", async (int id, ClaimsPrincipal u, IEngagementAdminService svc) =>
            PointsFeature.FromStatus(await svc.DeleteRewardAsync(id, Name(u))));

        admin.MapGet("/redemptions", async (string? status, IEngagementAdminService svc) =>
            Results.Ok(await svc.RedemptionsAsync(string.IsNullOrWhiteSpace(status) ? null : status)));
        foreach (var (path, decision) in new[] { ("approve", "Approve"), ("reject", "Reject"), ("deliver", "Deliver") })
            admin.MapPost($"/redemptions/{{id:int}}/{path}", async (int id, NoteRequest r, ClaimsPrincipal u, IEngagementAdminService svc) =>
                PointsFeature.FromStatus(await svc.RedemptionDecideAsync(id, decision, r.Note, Name(u))));

        admin.MapGet("/gift-messages", async (string? status, IEngagementAdminService svc) =>
            Results.Ok(await svc.GiftMessagesAsync(string.IsNullOrWhiteSpace(status) ? null : status)));
        admin.MapPost("/gift-messages/{id:int}/approve", async (int id, ClaimsPrincipal u, IEngagementAdminService svc) =>
            PointsFeature.FromStatus(await svc.GiftMessageDecideAsync(id, true, Name(u))));
        admin.MapPost("/gift-messages/{id:int}/hide", async (int id, ClaimsPrincipal u, IEngagementAdminService svc) =>
            PointsFeature.FromStatus(await svc.GiftMessageDecideAsync(id, false, Name(u))));

        admin.MapGet("/goal", async (IEngagementAdminService svc) => Results.Ok(await svc.GoalAsync()));
        admin.MapPut("/goal", async (JsonObject body, ClaimsPrincipal u, IEngagementAdminService svc) =>
        {
            var res = await svc.SaveGoalAsync(body, Name(u));
            return res.Status == "OK" ? Results.Ok(res) : Results.BadRequest(res);
        });

        admin.MapPost("/missions/{id:int}/flash", async (int id, LaunchFlashRequest r, ClaimsPrincipal u, IEngagementAdminService svc) =>
            PointsFeature.FromStatus(await svc.LaunchFlashAsync(id, r.Minutes, Name(u))));

        // המסך באולם: נתוני היעד, הקיר והבזק, ו"הצג עכשיו" של הגשה
        admin.MapGet("/show/points", async (IEngagementAdminService svc) => Results.Ok(await svc.ScreenAsync()));
        admin.MapPost("/show/wall", async (ShowWallRequest r, IShowService show) => Results.Ok(await show.ShowWallAsync(r.SubmissionId)));
    }

    static string? Key(HttpRequest req) => req.Headers[KeyHeader].ToString() is { Length: >= 8 and <= 80 } k ? k : null;
}
