using EinTova.Business.Points;
using EinTova.Models.Points;

namespace EinTova.Api.Mapping;

/// <summary>דגל כבוי = 404 (כמו כתובת שלא קיימת). הדגלים מ־PointsGate (מטמון 5 שניות)</summary>
internal static class PointsFeature
{
    public static RouteGroupBuilder RequireFeature(this RouteGroupBuilder group, Func<PointsConfig, bool> isOn)
    {
        group.AddEndpointFilter(async (ctx, next) =>
        {
            var gate = ctx.HttpContext.RequestServices.GetRequiredService<PointsGate>();
            return isOn(await gate.GetAsync()) ? await next(ctx) : Results.NotFound();
        });
        return group;
    }

    /// <summary>תוצאת פרוצדורה: OK / Duplicate (ניסיון חוזר) → 200, אחרת 400 עם אותו גוף</summary>
    public static IResult FromStatus(dynamic row) =>
        (string)row.Status is "OK" or "Duplicate" ? Results.Ok((object)row) : Results.BadRequest((object)row);
}
