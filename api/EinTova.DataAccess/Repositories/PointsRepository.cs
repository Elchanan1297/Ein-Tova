using System.Text.Json;
using Dapper;
using EinTova.Models.Admin;
using EinTova.Models.Points;
using Microsoft.Data.SqlClient;

namespace EinTova.DataAccess.Repositories;

/// <summary>נקודות, משימות, הגשות והתראות. כל החוקים (יתרה, כפילות, נעילה) בפרוצדורות של 023.</summary>
internal sealed class PointsRepository(SqlConnection db) : RepositoryBase(db)
{
    // ---------- הגדרות ----------
    public async Task<PointsConfig> GetConfigAsync()
    {
        var r = await Db.QueryFirstAsync(StoredProcedures.GetPointsConfig, commandType: Sp);
        return new PointsConfig((bool)r.PointsEnabled, (bool)r.MissionsEnabled, (bool)r.LeaderboardEnabled, (string)r.CurrencyName, (bool)r.Paused,
            (bool)r.RewardsEnabled, (bool)r.GiftsEnabled, (bool)r.GoalEnabled, (bool)r.FlashEnabled,
            (int)r.GiftMin, (int)r.GiftMax, (bool)r.GiftAllowAnonymous,
            (bool)r.AuctionsEnabled, (bool)r.RafflesEnabled);
    }

    // ---------- מוזמן ----------
    public Task<IEnumerable<dynamic>> GetMissionsAsync(int guestId) =>
        Db.QueryAsync(StoredProcedures.GetMissions, new { GuestId = guestId }, commandType: Sp);

    public async Task<(dynamic? Mission, dynamic? Last)> GetMissionAsync(int guestId, int missionId)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetMission, new { GuestId = guestId, MissionId = missionId }, commandType: Sp);
        var mission = await m.ReadFirstOrDefaultAsync();
        var last = await m.ReadFirstOrDefaultAsync();
        return (mission, last);
    }

    public Task<dynamic> SubmitAsync(int guestId, int missionId, string key, string? text, SubmissionMedia? media) =>
        Db.QueryFirstAsync(StoredProcedures.SubmitMission, new
        {
            GuestId = guestId, MissionId = missionId, Key = key, Text = text,
            MediaKind = media?.Kind, MediaKey = media?.Key, MediaType = media?.ContentType,
        }, commandType: Sp);

    public Task<dynamic> ResubmitAsync(int guestId, int submissionId, string? text, SubmissionMedia? media) =>
        Db.QueryFirstAsync(StoredProcedures.ResubmitMission, new
        {
            GuestId = guestId, SubmissionId = submissionId, Text = text,
            MediaKind = media?.Kind, MediaKey = media?.Key, MediaType = media?.ContentType,
        }, commandType: Sp);

    public Task<dynamic> CancelAsync(int guestId, int submissionId) =>
        Db.QueryFirstAsync(StoredProcedures.CancelSubmission, new { GuestId = guestId, SubmissionId = submissionId }, commandType: Sp);

    public Task<dynamic> GetWalletAsync(int guestId) =>
        Db.QueryFirstAsync(StoredProcedures.GetMyWallet, new { GuestId = guestId }, commandType: Sp);

    public Task<IEnumerable<dynamic>> GetTransactionsAsync(int guestId, int? beforeId, int take) =>
        Db.QueryAsync(StoredProcedures.GetMyTransactions, new { GuestId = guestId, BeforeId = beforeId, Take = take }, commandType: Sp);

    public Task<IEnumerable<dynamic>> GetSubmissionsAsync(int guestId) =>
        Db.QueryAsync(StoredProcedures.GetMySubmissions, new { GuestId = guestId }, commandType: Sp);

    /// <summary>guestId null = מנהל</summary>
    public async Task<SubmissionMedia?> GetMediaAsync(int submissionId, int? guestId)
    {
        var r = await Db.QueryFirstOrDefaultAsync<(string? Kind, string? Key, string? Type)>(
            StoredProcedures.GetSubmissionMedia, new { SubmissionId = submissionId, GuestId = guestId }, commandType: Sp);
        return r.Key is null ? null : new SubmissionMedia(r.Kind!, r.Key, r.Type ?? "application/octet-stream");
    }

    public async Task<(List<dynamic> Items, int Unread)> GetNotificationsAsync(int guestId, int take)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetNotifications, new { GuestId = guestId, Take = take }, commandType: Sp);
        var items = (await m.ReadAsync()).ToList();
        var unread = await m.ReadFirstAsync<int>();
        return (items, unread);
    }

    public Task<dynamic> MarkReadAsync(int guestId, int? upToId) =>
        Db.QueryFirstAsync(StoredProcedures.MarkNotificationsRead, new { GuestId = guestId, UpToId = upToId }, commandType: Sp);

    /// <summary>הפיד המשפחתי: רק מאושר ומפורסם ל־Family (הבדיקה בפרוצדורה)</summary>
    public Task<IEnumerable<dynamic>> GetFamilyFeedAsync(int skip, int take) =>
        Db.QueryAsync(StoredProcedures.GetFamilyFeed, new { Skip = skip, Take = take }, commandType: Sp);

    // ---------- אוטומטי ----------
    public async Task<List<(int GuestId, int MissionId, int Amount)>> GrantAutoAsync(string eventName, int guestId) =>
        (await Db.QueryAsync<(int, int, int)>(StoredProcedures.PointsGrantAuto, new { Event = eventName, GuestId = guestId }, commandType: Sp)).ToList();

    public async Task<List<(int GuestId, int MissionId, int Amount)>> SyncAutoAsync() =>
        (await Db.QueryAsync<(int, int, int)>(StoredProcedures.PointsSyncAuto, commandType: Sp, commandTimeout: 60)).ToList();

    /// <summary>התראה על משימות רגילות שנפתחו ועוד לא הודיעו עליהן. מחזיר כמה הודיעו</summary>
    public Task<int> AnnounceMissionsAsync() =>
        Db.ExecuteScalarAsync<int>(StoredProcedures.PointsAnnounceMissions, commandType: Sp);

    // ---------- מנהל: משימות ----------
    public Task<IEnumerable<dynamic>> AdminListMissionsAsync() =>
        Db.QueryAsync(StoredProcedures.AdminListMissions, commandType: Sp);

    public Task<dynamic> AdminSaveMissionAsync(string json, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSaveMission, new { Json = json, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminDuplicateMissionAsync(int missionId, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminDuplicateMission, new { MissionId = missionId, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminSetMissionActiveAsync(int missionId, bool active, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSetMissionActive, new { MissionId = missionId, Active = active, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminDeleteMissionAsync(int missionId, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminDeleteMission, new { MissionId = missionId, Admin = admin }, commandType: Sp);

    // ---------- מנהל: אישורים ----------
    public async Task<(List<dynamic> Items, List<dynamic> Counts)> AdminQueueAsync(string? status, int? missionId, int? guestId, string? inputType, int skip, int take)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.AdminSubmissionQueue,
            new { Status = status, MissionId = missionId, GuestId = guestId, InputType = inputType, Skip = skip, Take = take }, commandType: Sp);
        var items = (await m.ReadAsync()).ToList();
        var counts = (await m.ReadAsync()).ToList();
        return (items, counts);
    }

    public Task<IEnumerable<dynamic>> AdminHistoryAsync(int submissionId) =>
        Db.QueryAsync(StoredProcedures.AdminSubmissionHistory, new { SubmissionId = submissionId }, commandType: Sp);

    public Task<dynamic> AdminLockAsync(int submissionId, string admin, bool release) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSubmissionLock, new { SubmissionId = submissionId, Admin = admin, Release = release }, commandType: Sp);

    public Task<dynamic> AdminDecideAsync(int submissionId, string decision, string admin, string? note, int bonus, string visibility, long? rowVersion) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSubmissionDecide, new
        {
            SubmissionId = submissionId, Decision = decision, Admin = admin, Note = note, Bonus = bonus,
            Visibility = visibility, RowVersion = rowVersion,
        }, commandType: Sp);

    public Task<IEnumerable<dynamic>> AdminApproveBulkAsync(int[] ids, string admin, string visibility) =>
        Db.QueryAsync(StoredProcedures.AdminSubmissionsApproveBulk,
            new { Json = JsonSerializer.Serialize(ids), Admin = admin, Visibility = visibility }, commandType: Sp, commandTimeout: 120);

    public Task<dynamic> AdminPublishAsync(int submissionId, string visibility, string? publishAt, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSubmissionPublish,
            new { SubmissionId = submissionId, Visibility = visibility, PublishAt = publishAt, Admin = admin }, commandType: Sp);

    // ---------- מנהל: נקודות ----------
    public Task<dynamic> AdminGrantAsync(int guestId, string kind, int amount, string? reason, string admin, string key) =>
        Db.QueryFirstAsync(StoredProcedures.AdminPointsGrant,
            new { GuestId = guestId, Kind = kind, Amount = amount, Reason = reason, Admin = admin, Key = key }, commandType: Sp);

    public Task<dynamic> AdminReverseAsync(int txnId, string? reason, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminPointsReverse, new { TxnId = txnId, Reason = reason, Admin = admin }, commandType: Sp);

    public Task<IEnumerable<dynamic>> AdminWalletsAsync() =>
        Db.QueryAsync(StoredProcedures.AdminWallets, commandType: Sp);

    public Task<IEnumerable<dynamic>> AdminGuestTransactionsAsync(int guestId) =>
        Db.QueryAsync(StoredProcedures.AdminGuestTransactions, new { GuestId = guestId }, commandType: Sp);

    public Task<dynamic> AdminSetTestGuestAsync(int guestId, bool isTest, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSetTestGuest, new { GuestId = guestId, IsTest = isTest, Admin = admin }, commandType: Sp);

    public async Task<(dynamic Result, List<string> MediaKeys)> AdminResetTestDataAsync(string admin)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.AdminResetTestData, new { Admin = admin }, commandType: Sp, commandTimeout: 120);
        var res = await m.ReadFirstAsync();
        var keys = (await m.ReadAsync<string>()).ToList();
        return (res, keys);
    }

    public Task<dynamic> AdminDeleteSubmissionAsync(int submissionId, bool reversePoints, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminDeleteSubmission,
            new { SubmissionId = submissionId, ReversePoints = reversePoints, Admin = admin }, commandType: Sp);

    public async Task<(dynamic Result, List<string> MediaKeys)> AdminResetPointsAllAsync(string confirm, string admin)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.AdminResetPointsAll, new { Confirm = confirm, Admin = admin }, commandType: Sp, commandTimeout: 120);
        var res = await m.ReadFirstAsync();
        var keys = m.IsConsumed ? [] : (await m.ReadAsync<string>()).ToList();
        return (res, keys);
    }

    public async Task<(dynamic Summary, List<dynamic> Recent)> AdminDashboardAsync()
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.AdminPointsDashboard, commandType: Sp);
        var summary = await m.ReadFirstAsync();
        var recent = (await m.ReadAsync()).ToList();
        return (summary, recent);
    }

    public Task<dynamic> AdminBroadcastAsync(string? title, string? body, string? link, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminBroadcast, new { Title = title, Body = body, Link = link, Admin = admin }, commandType: Sp);

    public async Task<Dictionary<string, string?>> AdminGetSettingsAsync()
    {
        var rows = await Db.QueryAsync<(string Key, string? Value)>(StoredProcedures.AdminGetPointsSettings, commandType: Sp);
        return rows.ToDictionary(r => r.Key, r => r.Value);
    }

    public Task<SaveResult> AdminSaveSettingsAsync(string json, string admin) =>
        Db.QueryFirstAsync<SaveResult>(StoredProcedures.AdminSavePointsSettings, new { Json = json, Admin = admin }, commandType: Sp);
}
