using System.Text.Json;
using Dapper;
using Microsoft.Data.SqlClient;

namespace EinTova.DataAccess.Repositories;

/// <summary>שלב ג׳ של הנקודות: מכירה פומבית, הגרלות ואלבום. החוקים (שריון, הארכה, פעם אחת) בפרוצדורות של 025.</summary>
internal sealed class AuctionsRepository(SqlConnection db) : RepositoryBase(db)
{
    // ---------- מכירה ----------
    public Task<dynamic?> GetCurrentAuctionAsync(int? guestId) =>
        Db.QueryFirstOrDefaultAsync(StoredProcedures.GetCurrentAuction, new { GuestId = guestId }, commandType: Sp);

    public Task<dynamic> PlaceBidAsync(int guestId, int auctionId, int amount, string key) =>
        Db.QueryFirstAsync(StoredProcedures.PlaceBid, new { GuestId = guestId, AuctionId = auctionId, Amount = amount, Key = key }, commandType: Sp);

    public Task<dynamic> CloseAuctionAsync(int auctionId, bool force, string? admin) =>
        Db.QueryFirstAsync(StoredProcedures.CloseAuction, new { AuctionId = auctionId, Force = force, Admin = admin }, commandType: Sp);

    public Task<IEnumerable<int>> AuctionsDueAsync() =>
        Db.QueryAsync<int>(StoredProcedures.AuctionsDue, commandType: Sp);

    public Task<IEnumerable<dynamic>> AdminListAuctionsAsync() =>
        Db.QueryAsync(StoredProcedures.AdminListAuctions, commandType: Sp);

    public Task<dynamic> AdminSaveAuctionAsync(string json, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSaveAuction, new { Json = json, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminOpenAuctionAsync(int auctionId, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminOpenAuction, new { AuctionId = auctionId, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminCancelAuctionAsync(int auctionId, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminCancelAuction, new { AuctionId = auctionId, Admin = admin }, commandType: Sp);

    // ---------- הגרלות ----------
    public Task<IEnumerable<dynamic>> GetRafflesAsync(int guestId) =>
        Db.QueryAsync(StoredProcedures.GetRaffles, new { GuestId = guestId }, commandType: Sp);

    public Task<dynamic> BuyTicketsAsync(int guestId, int raffleId, int count, string key) =>
        Db.QueryFirstAsync(StoredProcedures.BuyRaffleTickets, new { GuestId = guestId, RaffleId = raffleId, Count = count, Key = key }, commandType: Sp);

    public Task<IEnumerable<dynamic>> AdminListRafflesAsync() =>
        Db.QueryAsync(StoredProcedures.AdminListRaffles, commandType: Sp);

    public Task<dynamic> AdminSaveRaffleAsync(string json, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminSaveRaffle, new { Json = json, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminOpenRaffleAsync(int raffleId, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminOpenRaffle, new { RaffleId = raffleId, Admin = admin }, commandType: Sp);

    public Task<dynamic> AdminCancelRaffleAsync(int raffleId, string admin) =>
        Db.QueryFirstAsync(StoredProcedures.AdminCancelRaffle, new { RaffleId = raffleId, Admin = admin }, commandType: Sp);

    public async Task<(string? Status, int WinnersCount, List<(int GuestId, int Tickets)> Entries)> GetRaffleEntriesAsync(int raffleId)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetRaffleEntries, new { RaffleId = raffleId }, commandType: Sp);
        var head = await m.ReadFirstOrDefaultAsync<(string Status, int WinnersCount)?>();
        var entries = (await m.ReadAsync<(int, int)>()).ToList();
        return (head?.Status, head?.WinnersCount ?? 0, entries);
    }

    public async Task<(dynamic Result, List<dynamic> Winners)> RecordDrawAsync(int raffleId, IReadOnlyList<int> winners, string admin)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.RecordRaffleDraw,
            new { RaffleId = raffleId, Json = JsonSerializer.Serialize(winners), Admin = admin }, commandType: Sp);
        var res = await m.ReadFirstAsync();
        var list = (string)res.Status == "OK" ? (await m.ReadAsync()).ToList() : new List<dynamic>();
        return (res, list);
    }

    public async Task<(dynamic? Raffle, List<string> Players, List<dynamic> Winners)> GetShowRaffleAsync()
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetShowRaffle, commandType: Sp);
        var raffle = await m.ReadFirstOrDefaultAsync();
        var players = (await m.ReadAsync<string>()).ToList();
        var winners = (await m.ReadAsync()).ToList();
        return (raffle, players, winners);
    }

    // ---------- אלבום ----------
    public Task<IEnumerable<dynamic>> AlbumItemsAsync() =>
        Db.QueryAsync(StoredProcedures.AdminAlbumItems, commandType: Sp);
}
