using EinTova.Business.Common;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Points;
using Microsoft.Extensions.Logging;

namespace EinTova.Business.Points;

/// <summary>
/// הצד של המוזמן: ארנק, משימות, הגשות והתראות. החוקים (כפילות, מגבלות, יתרה) בפרוצדורות;
/// כאן רק קבצים, כתובות חתומות ועדכונים חיים אחרי שהפרוצדורה סיימה.
/// </summary>
public interface IPointsService
{
    Task<dynamic> WalletAsync(int guestId);
    Task<IEnumerable<dynamic>> TransactionsAsync(int guestId, int? beforeId, int take);
    Task<IEnumerable<dynamic>> SubmissionsAsync(int guestId);
    Task<IEnumerable<dynamic>> MissionsAsync(int guestId);
    /// <summary>null = לא נמצאה (או לא בקהל היעד)</summary>
    Task<object?> MissionAsync(int guestId, int missionId);
    Task<dynamic> SubmitAsync(int guestId, int missionId, string key, SubmissionInput input);
    Task<dynamic> ResubmitAsync(int guestId, int submissionId, SubmissionInput input);
    Task<dynamic> CancelAsync(int guestId, int submissionId);
    Task<object> NotificationsAsync(int guestId);
    /// <summary>הפיד המשפחתי, עם כתובות חתומות לתמונות ולהקלטות</summary>
    Task<object> FeedAsync(int skip, int take);
    Task<dynamic> MarkReadAsync(int guestId, int? upToId);
    /// <summary>הקובץ של הגשה, אחרי בדיקת החתימה בכתובת</summary>
    Task<(Stream Stream, string ContentType)?> OpenMediaAsync(int submissionId, long exp, string? sig);
}

internal sealed class PointsService(PointsRepository repo, SubmissionFiles files, IPointsNotifier notifier, GoalSignal goal, ILogger<PointsService> log) : IPointsService
{
    public Task<dynamic> WalletAsync(int guestId) => repo.GetWalletAsync(guestId);

    public Task<IEnumerable<dynamic>> TransactionsAsync(int guestId, int? beforeId, int take) => repo.GetTransactionsAsync(guestId, beforeId, take);

    public Task<IEnumerable<dynamic>> SubmissionsAsync(int guestId) => repo.GetSubmissionsAsync(guestId);

    public Task<IEnumerable<dynamic>> MissionsAsync(int guestId) => repo.GetMissionsAsync(guestId);

    public async Task<object?> MissionAsync(int guestId, int missionId)
    {
        var (mission, last) = await repo.GetMissionAsync(guestId, missionId);
        if (mission is null) return null;
        string? mediaUrl = last is not null && last!.MediaKind is not null ? files.Url((int)last!.SubmissionId) : null;
        return new { mission, last, mediaUrl };
    }

    public async Task<dynamic> SubmitAsync(int guestId, int missionId, string key, SubmissionInput input)
    {
        var media = await SaveFileAsync(input);
        var res = await repo.SubmitAsync(guestId, missionId, key, TextClean.Clean(input.Text), media);
        if ((string)res.Status != "OK")
        {
            await DropAsync(media);
            return res;
        }
        if ((bool)res.Duplicate) await DropAsync(media); // ניסיון חוזר: ההגשה כבר נשמרה עם הקובץ הראשון
        await notifier.AdminsAsync(PointsEvents.QueueChanged);
        if ((string)res.SubmissionStatus == "Approved")
        {
            await notifier.GuestAsync(guestId, PointsEvents.WalletChanged, PointsEvents.SubmissionChanged, PointsEvents.Notification);
            goal.Touch();
        }
        return res;
    }

    public async Task<dynamic> ResubmitAsync(int guestId, int submissionId, SubmissionInput input)
    {
        var media = await SaveFileAsync(input);
        var res = await repo.ResubmitAsync(guestId, submissionId, TextClean.Clean(input.Text), media);
        if ((string)res.Status != "OK") await DropAsync(media);
        else await notifier.AdminsAsync(PointsEvents.QueueChanged);
        return res;
    }

    public async Task<dynamic> CancelAsync(int guestId, int submissionId)
    {
        var res = await repo.CancelAsync(guestId, submissionId);
        if ((string)res.Status == "OK") await notifier.AdminsAsync(PointsEvents.QueueChanged);
        return res;
    }

    public async Task<object> NotificationsAsync(int guestId)
    {
        var (items, unread) = await repo.GetNotificationsAsync(guestId, 30);
        return new { items, unread };
    }

    public Task<dynamic> MarkReadAsync(int guestId, int? upToId) => repo.MarkReadAsync(guestId, upToId);

    public async Task<object> FeedAsync(int skip, int take)
    {
        var items = (await repo.GetFamilyFeedAsync(skip, take)).ToList();
        foreach (IDictionary<string, object?> row in items)
            row["mediaUrl"] = row["MediaKind"] is null ? null : files.Url((int)row["SubmissionId"]!);
        var total = items.Count > 0 ? (int)items[0].Total : 0;
        return new { items, total };
    }

    public async Task<(Stream Stream, string ContentType)?> OpenMediaAsync(int submissionId, long exp, string? sig)
    {
        if (!files.IsValid(submissionId, exp, sig)) return null;
        var media = await repo.GetMediaAsync(submissionId, null);
        if (media is null) return null;
        var stream = files.Open(media.Key);
        return stream is null ? null : (stream, media.ContentType);
    }

    async Task<SubmissionMedia?> SaveFileAsync(SubmissionInput input)
    {
        if (input.File is not { Length: > 0 } data) return null;
        return input.FileContentType?.StartsWith("audio/", StringComparison.OrdinalIgnoreCase) == true
            ? await files.SaveAudioAsync(data)
            : await files.SaveImageAsync(data);
    }

    async Task DropAsync(SubmissionMedia? media)
    {
        if (media is null) return;
        try { await files.DeleteAsync(media.Key); }
        catch (Exception e) { log.LogWarning(e, "Could not delete unused submission file"); }
    }
}
