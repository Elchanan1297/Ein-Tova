using System.Security.Claims;
using EinTova.Api.Application;
using EinTova.Business.Auth;
using EinTova.Business.Music;
using EinTova.Models.Music;

namespace EinTova.Api.Mapping;

/// <summary>
/// הגמר המוזיקלי. מוזמן: המצב שלו ומענה (השמע רק במסך). מנהל: הגדרות, השאלות, והשלט.
/// הזמנים, המענה הכפול והניקוד נאכפים בפרוצדורות; התשובה הנכונה לא נשלחת לטלפון לפני החשיפה.
/// </summary>
public static class MusicMapping
{
    public static void MapMusicEndpoints(this WebApplication app)
    {
        var guest = app.MapGroup("/api/music").RequireAuthorization(AuthPolicies.Guest);

        // בלי מטמון בכלל (דפדפן / פרוקסי באולם): המצב משתנה כל כמה שניות
        guest.MapGet("/live", async (HttpContext ctx, ClaimsPrincipal u, IMusicService svc) =>
        {
            ctx.Response.Headers.CacheControl = "no-store";
            return Results.Ok(await svc.LiveAsync(TokenService.GuestId(u)));
        });

        guest.MapPost("/answer", async (MusicAnswerRequest r, ClaimsPrincipal u, IMusicService svc) =>
        {
            var status = await svc.AnswerAsync(TokenService.GuestId(u), r.QuestionId, r.OptionId);
            return status switch
            {
                "OK" => Results.Ok(new { status }),
                "AlreadyAnswered" => Results.Conflict(new { status }),
                "Disabled" => Results.NotFound(new { status }),
                _ => Results.BadRequest(new { status }),
            };
        }).RequireRateLimiting(RateLimits.GuestWrite);

        var admin = app.MapGroup("/api/admin").RequireAuthorization(AuthPolicies.Admin);
        admin.MapGet("/music/settings", async (IMusicAdminService svc) => Results.Ok(await svc.GetSettingsAsync()));
        admin.MapPut("/music/settings", async (MusicSettings s, IMusicAdminService svc) =>
        {
            var res = await svc.SaveSettingsAsync(s);
            return res.Status == "OK" ? Results.Ok(await svc.GetSettingsAsync()) : Results.BadRequest(res);
        });

        // השלט במצגת. כל פעולה מחזירה את מצב המצגת (כמו בחידון), ו־400 עם הסיבה כשלא בוצעה
        var show = admin.MapGroup("/show/music");
        show.MapGet("/questions", async (IMusicAdminService svc) => Results.Ok(await svc.QuestionsAsync()));
        show.MapPost("", async (IMusicAdminService svc) => Command(await svc.ShowAsync()));
        show.MapPost("/intro", async (IMusicAdminService svc) => Command(await svc.IntroAsync()));
        show.MapPost("/ask", async (MusicAskRequest r, IMusicAdminService svc) => Command(await svc.AskAsync(r.QuestionId)));
        show.MapPost("/next", async (IMusicAdminService svc) => Command(await svc.NextAsync()));
        show.MapPost("/pause", async (IMusicAdminService svc) => Command(await svc.PauseAsync()));
        show.MapPost("/resume", async (IMusicAdminService svc) => Command(await svc.ResumeAsync()));
        show.MapPost("/replay", async (IMusicAdminService svc) => Command(await svc.ReplayAsync()));
        show.MapPost("/reveal", async (IMusicAdminService svc) => Command(await svc.RevealAsync()));
        show.MapPost("/skip", async (IMusicAdminService svc) => Command(await svc.SkipAsync()));
        show.MapPost("/void", async (MusicVoidRequest r, IMusicAdminService svc) => Command(await svc.VoidAsync(r.QuestionId)));
        show.MapPost("/end", async (IMusicAdminService svc) => Command(await svc.EndAsync()));
    }

    static IResult Command(MusicCommand c) =>
        c.Status == "OK" ? Results.Ok(c.Snapshot) : Results.BadRequest(new { status = c.Status, snapshot = c.Snapshot });
}
