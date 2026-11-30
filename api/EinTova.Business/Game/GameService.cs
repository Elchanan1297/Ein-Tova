using EinTova.Business.Dashboard;
using EinTova.Business.Points;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Game;

namespace EinTova.Business.Game;

/// <summary>המשחק. החוקים עצמם (טיימר בשרת, ניסיון אחד, ניקוד) בפרוצדורות.</summary>
public interface IGameService
{
    Task<dynamic> StartAsync(int guestId);
    Task<object> NextAsync(int guestId);
    Task<dynamic> AnswerAsync(int guestId, int optionId);
    Task<dynamic> TimeoutAsync(int guestId);
    bool IsVoiceEvent(string eventType);
    Task<dynamic?> VoiceClipAsync(string eventType);
}

/// <remarks>
/// נקודות: אחרי שהפרוצדורה של המשחק סיימה (התחלה / תשובה נכונה / סיום), IPointsAutoService מזכה במשימות אוטומטיות.
/// הוא לא זורק שגיאות, ולא משנה את מה שהמשחק מחזיר.
/// </remarks>
internal sealed class GameService(GameRepository repo, DashboardSignal dashboard, IPointsAutoService points) : IGameService
{
    public async Task<dynamic> StartAsync(int guestId)
    {
        dashboard.Touch();
        var res = await repo.StartAttemptAsync(guestId);
        if ((string)res.Status == "OK") await points.OnGameEventAsync(GameEvents.GameStarted, guestId);
        return res;
    }

    public async Task<object> NextAsync(int guestId)
    {
        var (head, options) = await repo.NextQuestionAsync(guestId);
        return new { head, options };
    }

    public async Task<dynamic> AnswerAsync(int guestId, int optionId)
    {
        dashboard.Touch();
        return await AfterAnswer(guestId, await repo.SubmitAnswerAsync(guestId, optionId));
    }

    public async Task<dynamic> TimeoutAsync(int guestId)
    {
        dashboard.Touch();
        return await AfterAnswer(guestId, await repo.TimeoutAsync(guestId));
    }

    async Task<dynamic> AfterAnswer(int guestId, dynamic res)
    {
        if ((string)res.Status != "OK") return res;
        if (res.IsCorrect == true) await points.OnGameEventAsync(GameEvents.CorrectAnswer, guestId);
        if (res.IsFinished == true) await points.OnGameEventAsync(GameEvents.GameFinished, guestId);
        return res;
    }

    public bool IsVoiceEvent(string eventType) => VoiceEvents.All.Contains(eventType);

    public Task<dynamic?> VoiceClipAsync(string eventType) => repo.GetVoiceClipAsync(eventType);
}
