using EinTova.Business.Admin;
using EinTova.Business.Ai;
using EinTova.Business.Auth;
using EinTova.Business.Content;
using EinTova.Business.Dashboard;
using EinTova.Business.Game;
using EinTova.Business.Leaderboard;
using EinTova.Business.Media;
using EinTova.Business.Music;
using EinTova.Business.Phone;
using EinTova.Business.Photos;
using EinTova.Business.Points;
using EinTova.Business.SaveTheDate;
using EinTova.Business.Show;
using EinTova.DataAccess.Repositories;
using Microsoft.Data.SqlClient;
using EinTova.Infrastructure.Options;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace EinTova.Business;

/// <summary>
/// רישום שכבת ה־Business (וה־Repositories שמתחתיה, שה־Api לא רואה).
/// נקרא מ־Api/Application/ApplicationBusinessServices.cs.
/// </summary>
public static class BusinessRegistration
{
    public static IServiceCollection AddDataAccess(this IServiceCollection services, string connectionString)
    {
        // חיבור אחד לבקשה
        services.AddScoped(_ => new SqlConnection(connectionString));
        services.AddScoped<AuthRepository>();
        services.AddScoped<GameRepository>();
        services.AddScoped<ContentRepository>();
        services.AddScoped<SettingsRepository>();
        services.AddScoped<QuestionsRepository>();
        services.AddScoped<GuestsRepository>();
        services.AddScoped<PhotosRepository>();
        services.AddScoped<SaveTheDateRepository>();
        services.AddScoped<ShowRepository>();
        services.AddScoped<DashboardRepository>();
        services.AddScoped<AiRepository>();
        services.AddScoped<PointsRepository>();
        services.AddScoped<EngagementRepository>();
        services.AddScoped<AuctionsRepository>();
        services.AddScoped<MusicRepository>();
        return services;
    }

    public static IServiceCollection AddBusinessServices(this IServiceCollection services)
    {
        services.AddMemoryCache();

        services.AddSingleton<TokenService>();
        services.AddScoped<IAuthService, AuthService>();
        services.AddScoped<IGameService, GameService>();
        services.AddScoped<IPhoneGameService, PhoneGameService>();
        services.AddScoped<IDashboardService, DashboardService>();
        services.AddScoped<IInsightsService, InsightsService>();
        // "הדשבורד השתנה" למסכי הניהול (IDashboardNotifier נרשם ב־Api)
        services.AddSingleton<DashboardSignal>();
        services.AddHostedService<DashboardPulse>();
        services.AddScoped<ILeaderboardService, LeaderboardService>();
        services.AddScoped<IContentService, ContentService>();
        services.AddScoped<ISettingsService, SettingsService>();
        services.AddScoped<IQuestionsService, QuestionsService>();
        services.AddScoped<IGuestsService, GuestsService>();
        services.AddScoped<IMediaService, MediaService>();

        services.AddSingleton<PhotoProcessor>();
        services.AddSingleton(sp => PhotoUrls.FromJwtKey(sp.GetRequiredService<IOptions<JwtOptions>>().Value.Key));
        services.AddScoped<IPhotoService, PhotoService>();

        services.AddSingleton<ShowState>();
        services.AddScoped<IShowService, ShowService>();
        services.AddHostedService<LeaderboardPusher>();
        services.AddHostedService<QuizTicker>();

        // Save the date: מצב הנעילה (מטמון 5 שניות) ושליחת שינויים ללקוחות. ILockNotifier נרשם ב־Api
        services.AddSingleton<SaveTheDateGate>();
        services.AddScoped<ISaveTheDateService, SaveTheDateService>();
        services.AddHostedService<SaveTheDateWatcher>();

        // נקודות ומשימות: דגלים (מטמון 5 שניות), קבצי הגשות פרטיים, וזיכוי אוטומטי מהמשחק. IPointsNotifier נרשם ב־Api
        services.AddSingleton<PointsGate>();
        services.AddSingleton(sp => SubmissionFiles.Create(
            sp.GetRequiredService<EinTova.Infrastructure.Storage.ISubmissionStorage>(),
            sp.GetRequiredService<IOptions<JwtOptions>>().Value.Key));
        services.AddScoped<IPointsService, PointsService>();
        services.AddScoped<IPointsAdminService, PointsAdminService>();
        services.AddScoped<IPointsAutoService, PointsAutoService>();
        services.AddHostedService<PointsAutoSync>();
        // שלב ב׳: חנות, מתנות, יעד (אבני דרך נבדקות ב־GoalPulse, לכל היותר כל 2 שניות), בזק ומסך
        services.AddSingleton<GoalSignal>();
        services.AddHostedService<GoalPulse>();
        services.AddScoped<IEngagementService, EngagementService>();
        services.AddScoped<IEngagementAdminService, EngagementAdminService>();
        // שלב ג׳: מכירה פומבית (נסגרת לבד כשהזמן נגמר), הגרלות ואלבום
        services.AddScoped<IAuctionsService, AuctionsService>();
        services.AddScoped<IAuctionsAdminService, AuctionsAdminService>();
        services.AddHostedService<AuctionTicker>();

        // הגמר המוזיקלי: מצב חי ב־DB (MusicLive), המסך מקבל ב־ShowHub והטלפונים "השתנה" ב־StateHub. IMusicNotifier נרשם ב־Api
        services.AddSingleton<MusicState>();
        services.AddScoped<IMusicService, MusicService>();
        services.AddScoped<IMusicAdminService, MusicAdminService>();
        services.AddHostedService<MusicTicker>();
        return services;
    }
}
