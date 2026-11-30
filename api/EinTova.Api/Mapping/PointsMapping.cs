using System.Security.Claims;
using EinTova.Api.Application;
using EinTova.Business.Auth;
using EinTova.Business.Points;
using EinTova.Models.Points;

namespace EinTova.Api.Mapping;

/// <summary>
/// נקודות ומשימות למוזמן. כל קבוצה מאחורי דגל (כבוי = 404). הלקוח לא שולח סכומים: כל הניקוד בשרת.
/// פעולות שמשנות נקודות מקבלות מפתח (Idempotency-Key): לחיצה כפולה או ניסיון חוזר לא יוצרים כפילות.
/// </summary>
public static class PointsMapping
{
    const string KeyHeader = "Idempotency-Key";

    public static void MapPointsEndpoints(this WebApplication app)
    {
        var me = app.MapGroup("/api/me").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.PointsEnabled);

        me.MapGet("/wallet", async (ClaimsPrincipal u, IPointsService svc) => Results.Ok(await svc.WalletAsync(TokenService.GuestId(u))));

        me.MapGet("/transactions", async (int? before, int? take, ClaimsPrincipal u, IPointsService svc) =>
            Results.Ok(await svc.TransactionsAsync(TokenService.GuestId(u), before, take ?? 30)));

        me.MapGet("/submissions", async (ClaimsPrincipal u, IPointsService svc) =>
            Results.Ok(await svc.SubmissionsAsync(TokenService.GuestId(u))));

        me.MapGet("/notifications", async (ClaimsPrincipal u, IPointsService svc) =>
            Results.Ok(await svc.NotificationsAsync(TokenService.GuestId(u))));

        me.MapPost("/notifications/read", async (MarkReadRequest r, ClaimsPrincipal u, IPointsService svc) =>
            Results.Ok(await svc.MarkReadAsync(TokenService.GuestId(u), r.UpToId)));

        var missions = app.MapGroup("/api/missions").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.MissionsEnabled);

        missions.MapGet("", async (ClaimsPrincipal u, IPointsService svc) => Results.Ok(await svc.MissionsAsync(TokenService.GuestId(u))));

        missions.MapGet("/{id:int}", async (int id, ClaimsPrincipal u, IPointsService svc) =>
            await svc.MissionAsync(TokenService.GuestId(u), id) is { } m ? Results.Ok(m) : Results.NotFound());

        // הגשה: multipart (text, kind=image|audio, file). המפתח בכותרת Idempotency-Key
        missions.MapPost("/{id:int}/submissions", async (int id, HttpRequest req, ClaimsPrincipal u, IPointsService svc) =>
        {
            var key = req.Headers[KeyHeader].ToString();
            if (key.Length is < 8 or > 80) return MappingResults.Error(400, "BadKey", "חסר מפתח הגשה");
            return await Run(async () => await svc.SubmitAsync(TokenService.GuestId(u), id, key, await ReadInputAsync(req)));
        }).DisableAntiforgery().RequireRateLimiting(RateLimits.GuestWrite);

        // הפיד המשפחתי: רק מה שאושר ופורסם ל"פיד משפחתי"
        app.MapGroup("/api/feed").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.MissionsEnabled)
            .MapGet("", async (int? skip, int? take, IPointsService svc) => Results.Ok(await svc.FeedAsync(skip ?? 0, take ?? 20)));

        var subs = app.MapGroup("/api/submissions").RequireAuthorization(AuthPolicies.Guest).RequireFeature(c => c.MissionsEnabled);

        subs.MapPut("/{id:int}", async (int id, HttpRequest req, ClaimsPrincipal u, IPointsService svc) =>
            await Run(async () => await svc.ResubmitAsync(TokenService.GuestId(u), id, await ReadInputAsync(req))))
            .DisableAntiforgery().RequireRateLimiting(RateLimits.GuestWrite);

        subs.MapPost("/{id:int}/cancel", async (int id, ClaimsPrincipal u, IPointsService svc) =>
            PointsFeature.FromStatus(await svc.CancelAsync(TokenService.GuestId(u), id))).RequireRateLimiting(RateLimits.GuestWrite);

        // קובץ של הגשה: החתימה בכתובת היא ההרשאה (ניתנת רק לבעלים ולמנהל). בלי דגל: המנהל צריך גם כשכבוי
        app.MapGet("/api/submissions/{id:int}/media", async (int id, long e, string? s, HttpContext ctx, IPointsService svc) =>
        {
            if (await svc.OpenMediaAsync(id, e, s) is not { } file) return Results.NotFound();
            ctx.Response.Headers.CacheControl = "private, max-age=86400";
            ctx.Response.Headers["X-Content-Type-Options"] = "nosniff";
            return Results.Stream(file.Stream, file.ContentType, enableRangeProcessing: true);
        });
    }

    static async Task<SubmissionInput> ReadInputAsync(HttpRequest req)
    {
        if (!req.HasFormContentType) return new SubmissionInput(null, null, null, null);
        var form = await req.ReadFormAsync();
        var file = form.Files["file"];
        byte[]? data = null;
        if (file is { Length: > 0 } && file.Length <= SubmissionFiles.MaxImageBytes)
        {
            using var ms = new MemoryStream();
            await file.CopyToAsync(ms);
            data = ms.ToArray();
        }
        else if (file is { Length: > 0 }) throw new SubmissionFileException("TooBig", "הקובץ גדול מדי");
        // הסוג לפי מה שהטופס ביקש (image/audio). השרת בודק את התוכן עצמו בכל מקרה
        var kind = form["kind"].ToString() == "audio" ? "audio/" : "image/";
        return new SubmissionInput(form["text"].ToString(), data, file?.FileName, data is null ? null : kind);
    }

    static async Task<IResult> Run(Func<Task<dynamic>> action)
    {
        try
        {
            return PointsFeature.FromStatus(await action());
        }
        catch (SubmissionFileException e)
        {
            return MappingResults.Error(e.Code == "TooBig" ? 413 : 415, e.Code, e.Message);
        }
    }
}
