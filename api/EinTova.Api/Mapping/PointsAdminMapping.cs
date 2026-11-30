using System.Security.Claims;
using System.Text.Json.Nodes;
using EinTova.Api.Application;
using EinTova.Business.Auth;
using EinTova.Business.Points;
using EinTova.Models.Points;

namespace EinTova.Api.Mapping;

/// <summary>
/// ניהול נקודות ומשימות. לא מאחורי דגל: המנהל מכין משימות ומדליק כשמוכן.
/// שם המנהל (מהטוקן) נכנס לנעילות ול־AdminAudit.
/// </summary>
public static class PointsAdminMapping
{
    public static void MapPointsAdminEndpoints(this WebApplication app)
    {
        var admin = app.MapGroup("/api/admin").RequireAuthorization(AuthPolicies.Admin);
        static string Name(ClaimsPrincipal u) => TokenService.AdminName(u);

        // ---------- משימות ----------
        admin.MapGet("/missions", async (IPointsAdminService svc) => Results.Ok(await svc.MissionsAsync()));
        admin.MapPost("/missions", async (JsonObject body, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.SaveMissionAsync(body, Name(u))));
        admin.MapPut("/missions/{id:int}", async (int id, JsonObject body, ClaimsPrincipal u, IPointsAdminService svc) =>
        {
            body["missionId"] = id;
            return PointsFeature.FromStatus(await svc.SaveMissionAsync(body, Name(u)));
        });
        admin.MapPost("/missions/{id:int}/duplicate", async (int id, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.DuplicateMissionAsync(id, Name(u))));
        admin.MapPost("/missions/{id:int}/active", async (int id, SetFlagRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.SetMissionActiveAsync(id, r.Value, Name(u))));
        admin.MapDelete("/missions/{id:int}", async (int id, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.DeleteMissionAsync(id, Name(u))));

        // ---------- מרכז אישורים ----------
        admin.MapGet("/submissions", async (string? status, int? missionId, int? guestId, string? inputType, int? skip, int? take, IPointsAdminService svc) =>
            Results.Ok(await svc.QueueAsync(NullIfEmpty(status), missionId, guestId, NullIfEmpty(inputType), skip ?? 0, take ?? 50)));
        admin.MapGet("/submissions/{id:int}/history", async (int id, IPointsAdminService svc) => Results.Ok(await svc.HistoryAsync(id)));
        admin.MapPost("/submissions/{id:int}/lock", async (int id, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.LockAsync(id, Name(u), release: false)));
        admin.MapPost("/submissions/{id:int}/unlock", async (int id, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.LockAsync(id, Name(u), release: true)));
        foreach (var (path, decision) in new[] { ("approve", "Approve"), ("revise", "Revise"), ("reject", "Reject") })
            admin.MapPost($"/submissions/{{id:int}}/{path}", async (int id, DecideRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
                PointsFeature.FromStatus(await svc.DecideAsync(id, decision, r, Name(u))));
        admin.MapPost("/submissions/bulk-approve", async (BulkApproveRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            Results.Ok(await svc.ApproveBulkAsync(r, Name(u))));
        admin.MapPost("/submissions/{id:int}/delete", async (int id, DeleteSubmissionRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.DeleteSubmissionAsync(id, r.ReversePoints, Name(u))));
        admin.MapPost("/submissions/{id:int}/publish", async (int id, PublishRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.PublishAsync(id, r, Name(u))));

        // ---------- נקודות ----------
        admin.MapGet("/points/dashboard", async (IPointsAdminService svc) => Results.Ok(await svc.DashboardAsync()));
        admin.MapGet("/points/wallets", async (IPointsAdminService svc) => Results.Ok(await svc.WalletsAsync()));
        admin.MapGet("/points/{guestId:int}", async (int guestId, IPointsAdminService svc) => Results.Ok(await svc.GuestTransactionsAsync(guestId)));
        admin.MapPost("/points/adjust", async (PointsGrantRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.GrantAsync(r, Name(u))));
        admin.MapPost("/points/reverse", async (ReverseRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.ReverseAsync(r, Name(u))));
        admin.MapPost("/points/reset-test", async (ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.ResetTestDataAsync(Name(u))));
        admin.MapPost("/points/reset-all", async (ResetPointsRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.ResetAllAsync(r.Confirm, Name(u))));
        admin.MapPost("/guests/{id:int}/test", async (int id, SetFlagRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.SetTestGuestAsync(id, r.Value, Name(u))));
        admin.MapPost("/broadcast", async (BroadcastRequest r, ClaimsPrincipal u, IPointsAdminService svc) =>
            PointsFeature.FromStatus(await svc.BroadcastAsync(r, Name(u))));

        admin.MapGet("/points/settings", async (IPointsAdminService svc) => Results.Ok(await svc.SettingsAsync()));
        admin.MapPut("/points/settings", async (Dictionary<string, string?> values, ClaimsPrincipal u, IPointsAdminService svc) =>
        {
            var res = await svc.SaveSettingsAsync(values, Name(u));
            return res.Status == "OK" ? Results.Ok(res) : Results.BadRequest(res);
        });
    }

    static string? NullIfEmpty(string? s) => string.IsNullOrWhiteSpace(s) ? null : s;
}
