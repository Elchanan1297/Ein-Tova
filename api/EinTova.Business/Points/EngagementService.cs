using EinTova.Business.Common;
using System.Text.Json.Nodes;
using EinTova.Business.Show;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Admin;
using EinTova.Models.Points;

namespace EinTova.Business.Points;

/// <summary>שלב ב׳ למוזמן: חנות תגמולים, מתנות ויעד משפחתי. החוקים (יתרה, שריון, מלאי, מגבלות) בפרוצדורות של 024.</summary>
public interface IEngagementService
{
    Task<IEnumerable<dynamic>> RewardsAsync(int guestId);
    Task<IEnumerable<dynamic>> MyRedemptionsAsync(int guestId);
    Task<dynamic> RedeemAsync(int guestId, int rewardId, string key);
    Task<IEnumerable<dynamic>> GiftRecipientsAsync(int guestId);
    Task<dynamic> SendGiftAsync(int guestId, GiftRequest req, string key);
    Task<object> MyGiftsAsync(int guestId);
    Task<object> GoalAsync();
}

internal sealed class EngagementService(EngagementRepository repo, IPointsNotifier notifier) : IEngagementService
{
    public Task<IEnumerable<dynamic>> RewardsAsync(int guestId) => repo.GetRewardsAsync(guestId);

    public Task<IEnumerable<dynamic>> MyRedemptionsAsync(int guestId) => repo.GetMyRedemptionsAsync(guestId);

    public async Task<dynamic> RedeemAsync(int guestId, int rewardId, string key)
    {
        var res = await repo.RedeemAsync(guestId, rewardId, key);
        if ((string)res.Status == "OK")
        {
            await notifier.GuestAsync(guestId, PointsEvents.WalletChanged);
            if ((string)res.RedemptionStatus == "Pending") await notifier.AdminsAsync(PointsEvents.QueueChanged);
        }
        return res;
    }

    public Task<IEnumerable<dynamic>> GiftRecipientsAsync(int guestId) => repo.GiftRecipientsAsync(guestId);

    public async Task<dynamic> SendGiftAsync(int guestId, GiftRequest req, string key)
    {
        var res = await repo.SendGiftAsync(guestId, req.ToGuestId, req.Amount, TextClean.Clean(req.Message), req.Anonymous, key);
        if ((string)res.Status == "OK" && !(bool)res.Duplicate)
        {
            await notifier.GuestAsync(guestId, PointsEvents.WalletChanged);
            await notifier.GuestAsync(req.ToGuestId, PointsEvents.WalletChanged, PointsEvents.Notification);
            if ((string)res.MessageStatus == "Pending") await notifier.AdminsAsync(PointsEvents.QueueChanged);
        }
        return res;
    }

    public async Task<object> MyGiftsAsync(int guestId)
    {
        var (received, sent) = await repo.GetMyGiftsAsync(guestId);
        return new { received, sent };
    }

    public async Task<object> GoalAsync()
    {
        var (goal, milestones) = await repo.GetGoalAsync(admin: false);
        return new { goal.Target, goal.Progress, milestones };
    }
}

/// <summary>שלב ב׳ למנהל: תגמולים, מימושים, הקדשות, יעד, הפעלת בזק, ונתוני המסך באולם</summary>
public interface IEngagementAdminService
{
    Task<IEnumerable<dynamic>> RewardsAsync();
    Task<dynamic> SaveRewardAsync(JsonObject reward, string admin);
    Task<dynamic> DeleteRewardAsync(int rewardId, string admin);
    Task<object> RedemptionsAsync(string? status);
    Task<dynamic> RedemptionDecideAsync(int redemptionId, string decision, string? note, string admin);
    Task<object> GiftMessagesAsync(string? status);
    Task<dynamic> GiftMessageDecideAsync(int transferId, bool approve, string admin);
    Task<object> GoalAsync();
    Task<SaveResult> SaveGoalAsync(JsonObject goal, string admin);
    Task<dynamic> LaunchFlashAsync(int missionId, int minutes, string admin);
    /// <summary>למסך באולם: יעד, קיר התוכן (רק מאושר ומפורסם ל־Screen) ומשימות בזק פעילות</summary>
    Task<object> ScreenAsync();
}

internal sealed class EngagementAdminService(
    EngagementRepository repo, SubmissionFiles files, GoalSignal goal, IPointsNotifier notifier, IShowNotifier show) : IEngagementAdminService
{
    public Task<IEnumerable<dynamic>> RewardsAsync() => repo.AdminListRewardsAsync();

    public async Task<dynamic> SaveRewardAsync(JsonObject reward, string admin) =>
        await RewardsChanged(await repo.AdminSaveRewardAsync(reward.ToJsonString(), admin));

    public async Task<dynamic> DeleteRewardAsync(int rewardId, string admin) =>
        await RewardsChanged(await repo.AdminDeleteRewardAsync(rewardId, admin));

    public async Task<object> RedemptionsAsync(string? status)
    {
        var (items, counts) = await repo.AdminListRedemptionsAsync(status);
        return new { items, counts = counts.Select(c => new { status = (string)c.Status, count = (int)c.Count }) };
    }

    public async Task<dynamic> RedemptionDecideAsync(int redemptionId, string decision, string? note, string admin)
    {
        var res = await repo.AdminRedemptionDecideAsync(redemptionId, decision, note, admin);
        if ((string)res.Status == "OK")
        {
            await notifier.GuestAsync((int)res.GuestId, PointsEvents.WalletChanged, PointsEvents.Notification);
            await notifier.AdminsAsync(PointsEvents.QueueChanged);
        }
        return res;
    }

    public async Task<object> GiftMessagesAsync(string? status)
    {
        var (items, pending) = await repo.AdminGiftMessagesAsync(status);
        return new { items, pending };
    }

    public async Task<dynamic> GiftMessageDecideAsync(int transferId, bool approve, string admin)
    {
        var res = await repo.AdminGiftMessageDecideAsync(transferId, approve, admin);
        if ((string)res.Status == "OK")
        {
            await notifier.GuestAsync((int)res.GuestId, PointsEvents.Notification);
            await notifier.AdminsAsync(PointsEvents.QueueChanged);
        }
        return res;
    }

    public async Task<object> GoalAsync()
    {
        var (g, milestones) = await repo.GetGoalAsync(admin: true);
        return new { g.Enabled, g.Target, g.Progress, milestones };
    }

    public async Task<SaveResult> SaveGoalAsync(JsonObject body, string admin)
    {
        var res = await repo.AdminSaveGoalAsync(body.ToJsonString(), admin);
        if (res.Status == "OK") goal.Touch(); // אולי אבן דרך חדשה כבר הושגה
        return res;
    }

    public async Task<dynamic> LaunchFlashAsync(int missionId, int minutes, string admin)
    {
        var res = await repo.AdminLaunchFlashAsync(missionId, minutes, admin);
        if ((string)res.Status == "OK")
        {
            await notifier.AllGuestsAsync(PointsEvents.MissionsChanged);
            await notifier.AllGuestsAsync(PointsEvents.Notification);
            await show.PointsAsync("flash");
        }
        return res;
    }

    public async Task<object> ScreenAsync()
    {
        var (g, milestones) = await repo.GetGoalAsync(admin: false);
        var wall = (await repo.GetScreenWallAsync()).ToList();
        foreach (IDictionary<string, object?> row in wall)
            row["mediaUrl"] = row["MediaKind"] is null ? null : files.Url((int)row["SubmissionId"]!);
        var flash = await repo.GetActiveFlashAsync();
        return new { goal = new { g.Enabled, g.Target, g.Progress, milestones }, wall, flash };
    }

    async Task<dynamic> RewardsChanged(dynamic res)
    {
        if ((string)res.Status == "OK") await notifier.AllGuestsAsync(PointsEvents.MissionsChanged);
        return res;
    }
}
