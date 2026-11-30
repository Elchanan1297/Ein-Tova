using System.Text.Json;
using System.Text.Json.Nodes;
using EinTova.Business.Show;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Admin;
using EinTova.Models.Points;
using Microsoft.Extensions.Logging;

namespace EinTova.Business.Points;

/// <summary>ניהול: משימות, מרכז אישורים, נקודות, משתמשי בדיקה והגדרות. כל פעולה נרשמת ב־AdminAudit (בפרוצדורה)</summary>
public interface IPointsAdminService
{
    Task<IEnumerable<dynamic>> MissionsAsync();
    Task<dynamic> SaveMissionAsync(JsonObject mission, string admin);
    Task<dynamic> DuplicateMissionAsync(int missionId, string admin);
    Task<dynamic> SetMissionActiveAsync(int missionId, bool active, string admin);
    Task<dynamic> DeleteMissionAsync(int missionId, string admin);

    Task<object> QueueAsync(string? status, int? missionId, int? guestId, string? inputType, int skip, int take);
    Task<IEnumerable<dynamic>> HistoryAsync(int submissionId);
    Task<dynamic> LockAsync(int submissionId, string admin, bool release);
    Task<dynamic> DecideAsync(int submissionId, string decision, DecideRequest req, string admin);
    Task<IEnumerable<dynamic>> ApproveBulkAsync(BulkApproveRequest req, string admin);
    Task<dynamic> PublishAsync(int submissionId, PublishRequest req, string admin);
    /// <summary>מחיקת הגשה בכל סטטוס (גם אחרי פרסום), עם הקובץ שלה. Insufficient = הנקודות כבר נוצלו</summary>
    Task<dynamic> DeleteSubmissionAsync(int submissionId, bool reversePoints, string admin);

    Task<dynamic> GrantAsync(PointsGrantRequest req, string admin);
    Task<dynamic> ReverseAsync(ReverseRequest req, string admin);
    Task<IEnumerable<dynamic>> WalletsAsync();
    Task<IEnumerable<dynamic>> GuestTransactionsAsync(int guestId);
    Task<dynamic> SetTestGuestAsync(int guestId, bool isTest, string admin);
    Task<dynamic> ResetTestDataAsync(string admin);
    /// <summary>איפוס מלא של עולם הנקודות לכל המוזמנים (הקטלוג נשאר). confirm חייב להיות "RESET"</summary>
    Task<dynamic> ResetAllAsync(string? confirm, string admin);
    Task<object> DashboardAsync();
    Task<dynamic> BroadcastAsync(BroadcastRequest req, string admin);

    Task<Dictionary<string, string?>> SettingsAsync();
    /// <summary>המפתחות ב־camelCase (כמו ב־GET)</summary>
    Task<SaveResult> SaveSettingsAsync(Dictionary<string, string?> values, string admin);
}

internal sealed class PointsAdminService(
    PointsRepository repo, SubmissionFiles files, PointsGate gate, IPointsNotifier notifier, GoalSignal goal, IShowNotifier show,
    ILogger<PointsAdminService> log) : IPointsAdminService
{
    static readonly string[] Visibilities = ["Private", "Family", "Screen", "Album"];

    public Task<IEnumerable<dynamic>> MissionsAsync() => repo.AdminListMissionsAsync();

    public async Task<dynamic> SaveMissionAsync(JsonObject mission, string admin) =>
        await MissionsChanged(await repo.AdminSaveMissionAsync(mission.ToJsonString(), admin));

    public async Task<dynamic> DuplicateMissionAsync(int missionId, string admin) =>
        await MissionsChanged(await repo.AdminDuplicateMissionAsync(missionId, admin));

    public async Task<dynamic> SetMissionActiveAsync(int missionId, bool active, string admin) =>
        await MissionsChanged(await repo.AdminSetMissionActiveAsync(missionId, active, admin));

    public async Task<dynamic> DeleteMissionAsync(int missionId, string admin) =>
        await MissionsChanged(await repo.AdminDeleteMissionAsync(missionId, admin));

    public async Task<object> QueueAsync(string? status, int? missionId, int? guestId, string? inputType, int skip, int take)
    {
        var (items, counts) = await repo.AdminQueueAsync(status, missionId, guestId, inputType, skip, take);
        // תצוגה מקדימה בלי לצאת מהמסך: כתובת חתומה לקובץ
        foreach (IDictionary<string, object?> row in items)
            row["mediaUrl"] = row["MediaKind"] is null ? null : files.Url((int)row["SubmissionId"]!);
        // רשימה ולא מילון: מפתחות של מילון עוברים ל־camelCase בסריאליזציה
        return new { items, counts = counts.Select(c => new { status = (string)c.Status, count = (int)c.Count }) };
    }

    public Task<IEnumerable<dynamic>> HistoryAsync(int submissionId) => repo.AdminHistoryAsync(submissionId);

    public Task<dynamic> LockAsync(int submissionId, string admin, bool release) => repo.AdminLockAsync(submissionId, admin, release);

    public async Task<dynamic> DecideAsync(int submissionId, string decision, DecideRequest req, string admin)
    {
        long? rv = long.TryParse(req.RowVersion, out var v) ? v : null;
        var res = await repo.AdminDecideAsync(submissionId, decision, admin, req.Note, Math.Max(0, req.Bonus ?? 0), Visibility(req.Visibility), rv);
        if ((string)res.Status == "OK")
        {
            await notifier.GuestAsync((int)res.GuestId, PointsEvents.WalletChanged, PointsEvents.SubmissionChanged, PointsEvents.Notification);
            await notifier.AdminsAsync(PointsEvents.QueueChanged);
            if (decision == "Approve")
            {
                goal.Touch();
                if (Visibility(req.Visibility) == "Screen") await show.PointsAsync("wall");
                if (Visibility(req.Visibility) == "Family") await notifier.AllGuestsAsync(PointsEvents.FeedChanged);
            }
        }
        return res;
    }

    public async Task<IEnumerable<dynamic>> ApproveBulkAsync(BulkApproveRequest req, string admin)
    {
        var rows = (await repo.AdminApproveBulkAsync(req.Ids ?? [], admin, Visibility(req.Visibility))).ToList();
        foreach (var gid in rows.Where(r => (string)r.Status == "OK").Select(r => (int)r.GuestId).Distinct())
            await notifier.GuestAsync(gid, PointsEvents.WalletChanged, PointsEvents.SubmissionChanged, PointsEvents.Notification);
        await notifier.AdminsAsync(PointsEvents.QueueChanged);
        goal.Touch();
        if (Visibility(req.Visibility) == "Screen") await show.PointsAsync("wall");
        if (Visibility(req.Visibility) == "Family") await notifier.AllGuestsAsync(PointsEvents.FeedChanged);
        return rows;
    }

    public async Task<dynamic> PublishAsync(int submissionId, PublishRequest req, string admin)
    {
        var res = await repo.AdminPublishAsync(submissionId, req.Visibility, req.PublishAt, admin);
        if ((string)res.Status == "OK")
        {
            await notifier.AdminsAsync(PointsEvents.QueueChanged);
            await show.PointsAsync("wall"); // נוסף למסך או הוסר ממנו
            await notifier.AllGuestsAsync(PointsEvents.FeedChanged); // אולי נוסף לפיד או הוסר ממנו
        }
        return res;
    }

    public async Task<dynamic> DeleteSubmissionAsync(int submissionId, bool reversePoints, string admin)
    {
        var res = await repo.AdminDeleteSubmissionAsync(submissionId, reversePoints, admin);
        if ((string)res.Status != "OK") return res;
        if (res.MediaKey is string key) await DeleteFile(key);
        await notifier.GuestAsync((int)res.GuestId, PointsEvents.WalletChanged);
        await notifier.AdminsAsync(PointsEvents.QueueChanged);
        if ((int)res.Reversed > 0) goal.Touch();
        if ((bool)res.WasPublic)
        {
            await show.PointsAsync("wall");
            await notifier.AllGuestsAsync(PointsEvents.FeedChanged);
        }
        return new DeleteSubmissionResult("OK", (int)res.Reversed);
    }

    public async Task<dynamic> ResetAllAsync(string? confirm, string admin)
    {
        var (res, keys) = await repo.AdminResetPointsAllAsync(confirm ?? "", admin);
        if ((string)res.Status != "OK") return res;
        foreach (var key in keys) await DeleteFile(key);
        goal.Touch();
        await notifier.AllGuestsAsync(PointsEvents.WalletChanged);
        await notifier.AllGuestsAsync(PointsEvents.FeedChanged);
        await notifier.AdminsAsync(PointsEvents.QueueChanged);
        await show.PointsAsync("wall");
        await show.PointsAsync("auction");
        await show.PointsAsync("raffle");
        return res;
    }

    async Task DeleteFile(string key)
    {
        try { await files.DeleteAsync(key); }
        catch (Exception e) { log.LogWarning(e, "Could not delete submission file {Key}", key); }
    }

    public async Task<dynamic> GrantAsync(PointsGrantRequest req, string admin)
    {
        // מפתח מהלקוח (לחיצה כפולה / ניסיון חוזר = אותה תנועה). בלי מפתח: חדש
        var key = string.IsNullOrWhiteSpace(req.Key) || req.Key.Length > 80 ? Guid.NewGuid().ToString("N") : req.Key;
        var res = await repo.AdminGrantAsync(req.GuestId, req.Kind, req.Amount, req.Reason, admin, "admin:" + key);
        if ((string)res.Status == "OK")
        {
            await notifier.GuestAsync(req.GuestId, PointsEvents.WalletChanged, PointsEvents.Notification);
            goal.Touch();
        }
        return res;
    }

    public async Task<dynamic> ReverseAsync(ReverseRequest req, string admin)
    {
        var res = await repo.AdminReverseAsync(req.TxnId, req.Reason, admin);
        if ((string)res.Status == "OK")
        {
            await notifier.GuestAsync((int)res.GuestId, PointsEvents.WalletChanged);
            goal.Touch();
        }
        return res;
    }

    public Task<IEnumerable<dynamic>> WalletsAsync() => repo.AdminWalletsAsync();

    public Task<IEnumerable<dynamic>> GuestTransactionsAsync(int guestId) => repo.AdminGuestTransactionsAsync(guestId);

    public Task<dynamic> SetTestGuestAsync(int guestId, bool isTest, string admin) => repo.AdminSetTestGuestAsync(guestId, isTest, admin);

    public async Task<dynamic> ResetTestDataAsync(string admin)
    {
        var (res, keys) = await repo.AdminResetTestDataAsync(admin);
        foreach (var key in keys)
        {
            try { await files.DeleteAsync(key); }
            catch (Exception e) { log.LogWarning(e, "Could not delete test submission file"); }
        }
        await notifier.AllGuestsAsync(PointsEvents.WalletChanged);
        await notifier.AdminsAsync(PointsEvents.QueueChanged);
        return res;
    }

    public async Task<object> DashboardAsync()
    {
        var (summary, recent) = await repo.AdminDashboardAsync();
        return new { summary, recent };
    }

    public async Task<dynamic> BroadcastAsync(BroadcastRequest req, string admin)
    {
        var res = await repo.AdminBroadcastAsync(req.Title, req.Body, req.Link, admin);
        if ((string)res.Status == "OK") await notifier.AllGuestsAsync(PointsEvents.Notification);
        return res;
    }

    public async Task<Dictionary<string, string?>> SettingsAsync() =>
        (await repo.AdminGetSettingsAsync()).ToDictionary(kv => Camel(kv.Key), kv => kv.Value);

    public async Task<SaveResult> SaveSettingsAsync(Dictionary<string, string?> values, string admin)
    {
        var json = JsonSerializer.Serialize(values.ToDictionary(kv => Pascal(kv.Key), kv => kv.Value));
        var res = await repo.AdminSaveSettingsAsync(json, admin);
        if (res.Status != "OK") return res with { Field = res.Field is null ? null : Camel(res.Field) };
        gate.Invalidate();
        // הלקוחות טוענים מחדש את /api/config ואת המשימות (מודול נדלק או כבה)
        await notifier.AllGuestsAsync(PointsEvents.MissionsChanged);
        return res;
    }

    async Task<dynamic> MissionsChanged(dynamic res)
    {
        if ((string)res.Status != "OK") return res;
        await notifier.AllGuestsAsync(PointsEvents.MissionsChanged);
        // משימה שנפתחה עכשיו: התראה לקהל שלה (פעם אחת). כישלון כאן לא מפיל את השמירה, ה־sync ישלים
        try
        {
            if (await repo.AnnounceMissionsAsync() > 0) await notifier.AllGuestsAsync(PointsEvents.Notification);
        }
        catch (Exception e)
        {
            log.LogWarning(e, "Mission announce failed; the sync job will retry");
        }
        return res;
    }

    static string Visibility(string? v) => v is not null && Visibilities.Contains(v) ? v : "Private";
    static string Pascal(string s) => char.ToUpperInvariant(s[0]) + s[1..];
    static string Camel(string s) => char.ToLowerInvariant(s[0]) + s[1..];
}
