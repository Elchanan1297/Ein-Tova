using EinTova.Api.Hubs;
using EinTova.Api.Mapping;

namespace EinTova.Api.Application;

/// <summary>כל נקודות הקצה, לפי תחום</summary>
public static class ApplicationMappings
{
    public static WebApplication MapApplicationEndpoints(this WebApplication app)
    {
        app.MapPublicEndpoints();
        app.MapLoginEndpoints();
        app.MapGameEndpoints();
        app.MapPhoneEndpoints();

        app.MapAdminSettingsEndpoints();
        app.MapQuestionsEndpoints();
        app.MapGuestsEndpoints();
        app.MapContentEndpoints();
        app.MapPhotosEndpoints();
        app.MapShowEndpoints();
        app.MapSaveTheDateEndpoints();
        app.MapDashboardEndpoints();
        app.MapAiEndpoints();
        app.MapPointsEndpoints();
        app.MapPointsAdminEndpoints();
        app.MapEngagementEndpoints();
        app.MapAuctionsEndpoints();
        app.MapMusicEndpoints();

        app.MapHub<ShowHub>("/hubs/show");
        app.MapHub<StateHub>("/hubs/state");
        app.MapHub<DashboardHub>("/hubs/dashboard");
        app.MapHub<PointsHub>("/hubs/points");

        // כתובת API שלא קיימת: 404 (ולא דף האפליקציה)
        app.MapFallback("/api/{**rest}", () => Results.NotFound());
        // ניווט ישיר לכתובת באפליקציה (למשל /photos) מחזיר את Angular
        app.MapFallbackToFile("index.html");
        return app;
    }
}
