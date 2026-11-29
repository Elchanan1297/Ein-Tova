using Dapper;
using EinTova.Models.Admin;
using Microsoft.Data.SqlClient;

namespace EinTova.DataAccess.Repositories;

/// <summary>שלב ב׳ של הנקודות: חנות, מתנות, יעד, בזק וקיר המסך. החוקים בפרוצדורות של 024.</summary>
internal sealed class EngagementRepository(SqlConnection db) : RepositoryBase(db)
{
    // ---------- חנות ----------
    public Task<IEnumerable<dynamic>> GetRewardsAsync(int guestId) =>
        Db.QueryAsync(StoredProcedures.GetRewards, new { GuestId = guestId }, commandType: Sp);

    public Task<IEnumerable<dynamic>> GetMyRedemptionsAsync(int guestId) =>
        Db.QueryAsync(StoredProcedures.GetMyRedemptions, new { GuestId = guestId }, commandType: Sp);

    public Task<dynamic> RedeemAsync(int guestId, int rewardId, string key) =>
        Db.QueryFirstAsync(StoredProcedures.RedeemReward, new { GuestId = guestId, RewardId = rewardId, Key = key }, commandType: Sp);

    // ---------- מתנות ----------
    public Task<IEnumerable<dynamic>> GiftRecipientsAsync(int guestId) =>
        Db.QueryAsync(StoredProcedures.GiftRecipients, new { GuestId = guestId }, commandType: Sp);

    public Task<dynamic> SendGiftAsync(int from, int to, int amount, string? message, bool anonymous, string key) =>
        Db.QueryFirstAsync(StoredProcedures.SendGift,
            new { FromGuestId = from, ToGuestId = to, Amount = amount, Message = message, Anonymous = anonymous, Key = key }, commandType: Sp);

    public async Task<(List<dynamic> Received, List<dynamic> Sent)> GetMyGiftsAsync(int guestId)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetMyGifts, new { GuestId = guestId }, commandType: Sp);
        var received = (await m.ReadAsync()).ToList();
        var sent = (await m.ReadAsync()).ToList();
        return (received, sent);
    }

    // ---------- יעד ----------
    public async Task<(dynamic Goal, List<dynamic> Milestones)> GetGoalAsync(bool admin)
    {
        using var m = await Db.QueryMultipleAsync(admin ? StoredProcedures.AdminGetGoal : StoredProcedures.GetGoal, commandType: Sp);
        var goal = await m.ReadFirstAsync();
        var milestones = (await m.ReadAsync()).ToList();
        return (goal, milestones);
    }

    public async Task<List<dynamic>> CheckMilestonesAsync() =>
        (await Db.QueryAsync(StoredProcedures.GoalCheckMilestones, commandType: Sp)).ToList();

    public Task<SaveResult> AdminSaveGoalAsync(string json, string admin) =>
        Db.QueryFirstAsync<SaveResult>(StoredProcedures.AdminSaveGoal, new { Json = json, Admin = admin }, commandType: Sp);

    // ---------- בזק ומסך ----------
    public Task<IEnumerable<dynamic>> GetActiveFlashAsync() =>
        Db.QueryAsync(StoredProcedures.GetActiveFlash, commandType: Sp);

    public Task<IEnumerable<dynamic>> GetScreenWallAsync() =>
        Db.QueryAsync(StoredProcedures.GetScreenWall, commandType: Sp);

    public Task<dynamic> AdminLaunchFlashAsync(int missionId, int minutes, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminLaunchFlash, new { MissionId = missionId, Minutes = minutes, Admin = admin }, commandType: Sp);

    // ---------- מנהל: תגמולים, מימושים, הקדשות ----------
    public Task<IEnumerable<dynamic>> AdminListRewardsAsync() =>
        Db.QueryAsync(StoredProcedures.AdminListRewards, commandType: Sp);

    public Task<dynamic> AdminSaveRewardAsync(string json, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSaveReward, new { Json = json, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminDeleteRewardAsync(int rewardId, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminDeleteReward, new { RewardId = rewardId, Admin = admin }, commandType: Sp);

    public async Task<(List<dynamic> Items, List<dynamic> Counts)> AdminListRedemptionsAsync(string? status)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.AdminListRedemptions, new { Status = status }, commandType: Sp);
        var items = (await m.ReadAsync()).ToList();
        var counts = (await m.ReadAsync()).ToList();
        return (items, counts);
    }

    public Task<dynamic> AdminRedemptionDecideAsync(int redemptionId, string decision, string? note, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminRedemptionDecide,
            new { RedemptionId = redemptionId, Decision = decision, Note = note, Admin = admin }, commandType: Sp);

    public async Task<(List<dynamic> Items, int Pending)> AdminGiftMessagesAsync(string? status)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.AdminGiftMessages, new { Status = status }, commandType: Sp);
        var items = (await m.ReadAsync()).ToList();
        var pending = await m.ReadFirstAsync<int>();
        return (items, pending);
    }

    public Task<dynamic> AdminGiftMessageDecideAsync(int transferId, bool approve, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminGiftMessageDecide, new { TransferId = transferId, Approve = approve, Admin = admin }, commandType: Sp);
}
