using EinTova.Business.Dashboard;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Music;

namespace EinTova.Business.Music;

/// <summary>הגמר מצד המוזמן: המצב שלו, ומענה. הזמן, המענה הכפול והניקוד נאכפים בפרוצדורה</summary>
public interface IMusicService
{
    Task<MusicLive> LiveAsync(int guestId);
    /// <summary>Status: OK | Disabled | NoGuest | NotActive | NotOpen | Closed | BadOption | AlreadyAnswered</summary>
    Task<string> AnswerAsync(int guestId, int questionId, int optionId, bool viaPhone = false);
}

internal sealed class MusicService(MusicRepository repo, MusicState state, DashboardSignal dashboard) : IMusicService
{
    public Task<MusicLive> LiveAsync(int guestId) => repo.GetLiveAsync(guestId);

    public async Task<string> AnswerAsync(int guestId, int questionId, int optionId, bool viaPhone = false)
    {
        var status = await repo.SubmitAsync(guestId, questionId, optionId, viaPhone);
        if (status == "OK")
        {
            state.Answered();
            dashboard.Touch();
        }
        return status;
    }
}
