using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using EinTova.Business.Show;
using EinTova.DataAccess.Repositories;
using EinTova.Models.Points;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace EinTova.Business.Points;

/// <summary>תוצאת הגרלה. AlreadyDrawn = כבר הוגרלה קודם, והתוצאה היא הקיימת</summary>
public record RaffleDrawResult(string Status, bool AlreadyDrawn, IReadOnlyList<dynamic> Winners);

/// <summary>שלב ג׳ למוזמן: המכירה הפומבית והגרלות. השריון, ההארכה והחיוב בפרוצדורות של 025.</summary>
public interface IAuctionsService
{
    Task<dynamic?> CurrentAuctionAsync(int guestId);
    Task<dynamic> BidAsync(int guestId, int auctionId, int amount, string key);
    Task<IEnumerable<dynamic>> RafflesAsync(int guestId);
    Task<dynamic> BuyTicketsAsync(int guestId, int raffleId, int count, string key);
}

internal sealed class AuctionsService(AuctionsRepository repo, IPointsNotifier notifier, IShowNotifier show) : IAuctionsService
{
    public Task<dynamic?> CurrentAuctionAsync(int guestId) => repo.GetCurrentAuctionAsync(guestId);

    public async Task<dynamic> BidAsync(int guestId, int auctionId, int amount, string key)
    {
        var res = await repo.PlaceBidAsync(guestId, auctionId, amount, key);
        if ((string)res.Status == "OK" && !(bool)res.Duplicate)
        {
            await notifier.GuestAsync(guestId, PointsEvents.WalletChanged);
            if (res.PrevLeader is int prev && prev != guestId) await notifier.GuestAsync(prev, PointsEvents.WalletChanged, PointsEvents.Notification);
            await notifier.AllGuestsAsync(PointsEvents.AuctionChanged);
            await show.PointsAsync("auction");
        }
        return res;
    }

    public Task<IEnumerable<dynamic>> RafflesAsync(int guestId) => repo.GetRafflesAsync(guestId);

    public async Task<dynamic> BuyTicketsAsync(int guestId, int raffleId, int count, string key)
    {
        var res = await repo.BuyTicketsAsync(guestId, raffleId, count, key);
        if ((string)res.Status == "OK")
        {
            await notifier.GuestAsync(guestId, PointsEvents.WalletChanged);
            await show.PointsAsync("raffle");
        }
        return res;
    }
}

/// <summary>שלב ג׳ למנהל: מכירות, הגרלות (ההגרלה עצמה כאן, עם RandomNumberGenerator), אלבום ברכות ונתוני המסך</summary>
public interface IAuctionsAdminService
{
    Task<IEnumerable<dynamic>> AuctionsAsync();
    Task<dynamic> SaveAuctionAsync(JsonObject body, string admin);
    Task<dynamic> OpenAuctionAsync(int auctionId, string admin);
    Task<dynamic> CloseAuctionAsync(int auctionId, string admin);
    Task<dynamic> CancelAuctionAsync(int auctionId, string admin);
    Task<IEnumerable<dynamic>> RafflesAsync();
    Task<dynamic> SaveRaffleAsync(JsonObject body, string admin);
    Task<dynamic> OpenRaffleAsync(int raffleId, string admin);
    /// <summary>הגרלה פעם אחת. אם כבר הוגרלה, מחזיר את התוצאה הקיימת (לא מגריל שוב)</summary>
    Task<RaffleDrawResult> DrawRaffleAsync(int raffleId, string admin);
    Task<dynamic> CancelRaffleAsync(int raffleId, string admin);
    /// <summary>ZIP: index.html (מוכן להדפסה) וכל הקבצים, מכל מה שאושר ופורסם ל"אלבום לאבא"</summary>
    Task<byte[]> AlbumZipAsync();
    /// <summary>למסך באולם: המכירה הנוכחית וההגרלה האחרונה</summary>
    Task<object> StageAsync();
}

internal sealed class AuctionsAdminService(
    AuctionsRepository repo, SubmissionFiles files, IPointsNotifier notifier, IShowNotifier show, ILogger<AuctionsAdminService> log) : IAuctionsAdminService
{
    public Task<IEnumerable<dynamic>> AuctionsAsync() => repo.AdminListAuctionsAsync();

    public Task<dynamic> SaveAuctionAsync(JsonObject body, string admin) => repo.AdminSaveAuctionAsync(body.ToJsonString(), admin);

    public async Task<dynamic> OpenAuctionAsync(int auctionId, string admin) =>
        await AuctionChanged(await repo.AdminOpenAuctionAsync(auctionId, admin), notifyAll: true);

    public async Task<dynamic> CloseAuctionAsync(int auctionId, string admin) =>
        await AuctionChanged(await repo.CloseAuctionAsync(auctionId, force: true, admin), notifyAll: true);

    public async Task<dynamic> CancelAuctionAsync(int auctionId, string admin) =>
        await AuctionChanged(await repo.AdminCancelAuctionAsync(auctionId, admin), notifyAll: true);

    public Task<IEnumerable<dynamic>> RafflesAsync() => repo.AdminListRafflesAsync();

    public Task<dynamic> SaveRaffleAsync(JsonObject body, string admin) => repo.AdminSaveRaffleAsync(body.ToJsonString(), admin);

    public async Task<dynamic> OpenRaffleAsync(int raffleId, string admin) =>
        await RaffleChanged(await repo.AdminOpenRaffleAsync(raffleId, admin));

    public async Task<RaffleDrawResult> DrawRaffleAsync(int raffleId, string admin)
    {
        var (status, count, entries) = await repo.GetRaffleEntriesAsync(raffleId);
        if (status is null) return new RaffleDrawResult("NotFound", false, []);
        // אם כבר הוגרלה, ההגרלה החדשה לא נרשמת: הפרוצדורה מחזירה את התוצאה הקיימת
        var winners = status == "Open" ? Draw(entries, count) : [];
        var (res, list) = await repo.RecordDrawAsync(raffleId, winners, admin);
        if ((string)res.Status == "OK")
        {
            await notifier.AllGuestsAsync(PointsEvents.RaffleChanged);
            await notifier.AllGuestsAsync(PointsEvents.Notification);
            await show.PointsAsync("raffle", new { raffleId, winners = list.Select(w => (string)w.FullName) });
        }
        return new RaffleDrawResult((string)res.Status, (bool)res.AlreadyDrawn, list);
    }

    public async Task<dynamic> CancelRaffleAsync(int raffleId, string admin)
    {
        var res = await repo.AdminCancelRaffleAsync(raffleId, admin);
        if ((string)res.Status == "OK") await notifier.AllGuestsAsync(PointsEvents.WalletChanged);
        return await RaffleChanged(res);
    }

    /// <summary>
    /// בחירה לפי מספר הכרטיסים, בלי החזרה (זוכה אחד לא נבחר פעמיים), עם RandomNumberGenerator.
    /// </summary>
    internal static List<int> Draw(List<(int GuestId, int Tickets)> entries, int count)
    {
        var pool = entries.Where(e => e.Tickets > 0).ToList();
        var winners = new List<int>();
        while (winners.Count < count && pool.Count > 0)
        {
            var total = pool.Sum(e => e.Tickets);
            var pick = RandomNumberGenerator.GetInt32(total);
            var i = 0;
            for (var acc = pool[0].Tickets; acc <= pick; acc += pool[++i].Tickets) { }
            winners.Add(pool[i].GuestId);
            pool.RemoveAt(i);
        }
        return winners;
    }

    public async Task<byte[]> AlbumZipAsync()
    {
        var items = (await repo.AlbumItemsAsync()).ToList();
        using var ms = new MemoryStream();
        using (var zip = new ZipArchive(ms, ZipArchiveMode.Create, leaveOpen: true))
        {
            var html = new StringBuilder();
            html.Append("<!doctype html><html lang=\"he\" dir=\"rtl\"><head><meta charset=\"utf-8\"><title>אלבום ברכות לאבא</title>")
                .Append("<style>body{font-family:Assistant,Arial,sans-serif;max-width:760px;margin:40px auto;padding:0 20px;color:#1E2235}")
                .Append("h1{font-family:'Frank Ruhl Libre',serif;color:#9A7634;text-align:center}")
                .Append("article{break-inside:avoid;border-bottom:1px solid #D9B66F;padding:24px 0}")
                .Append(".m{color:#9A7634;font-size:14px}.t{font-size:20px;line-height:1.6;white-space:pre-line}")
                .Append("img{max-width:100%;border-radius:12px}.w{color:#555}</style></head><body><h1>אלבום ברכות לאבא</h1>");
            foreach (var it in items)
            {
                int id = it.SubmissionId;
                html.Append("<article>").Append("<p class=\"m\">").Append(Enc((string)it.MissionTitle)).Append("</p>");
                if (it.PayloadText is string text && text.Length > 0) html.Append("<p class=\"t\">").Append(Enc(text)).Append("</p>");
                if (it.MediaKey is string key)
                {
                    var ext = Ext((string?)it.MediaType);
                    var name = $"files/{id}{ext}";
                    await using var src = files.Open(key);
                    if (src is not null)
                    {
                        var entry = zip.CreateEntry(name, CompressionLevel.NoCompression);
                        await using var dst = entry.Open();
                        await src.CopyToAsync(dst);
                        html.Append((string?)it.MediaKind == "audio"
                            ? $"<p><audio controls src=\"{name}\"></audio></p>"
                            : $"<p><img src=\"{name}\" alt=\"\"></p>");
                    }
                    else log.LogWarning("Album: missing file for submission {Id}", id);
                }
                html.Append("<p class=\"w\">").Append(Enc((string)it.GuestName)).Append(" · ").Append(Enc((string)it.FamilyName))
                    .Append(" · ").Append(((DateTime)it.CreatedAt).ToString("dd/MM/yyyy")).Append("</p></article>");
            }
            if (items.Count == 0) html.Append("<p>עוד אין ברכות שסומנו לאלבום.</p>");
            html.Append("</body></html>");
            var index = zip.CreateEntry("index.html");
            await using (var w = new StreamWriter(index.Open(), new UTF8Encoding(true))) await w.WriteAsync(html.ToString());
        }
        return ms.ToArray();
    }

    public async Task<object> StageAsync()
    {
        var auction = await repo.GetCurrentAuctionAsync(null);
        var (raffle, players, winners) = await repo.GetShowRaffleAsync();
        return new { auction, raffle = raffle is null ? null : new { info = raffle, players, winners } };
    }

    async Task<dynamic> AuctionChanged(dynamic res, bool notifyAll)
    {
        if ((string)res.Status == "OK")
        {
            if (notifyAll)
            {
                await notifier.AllGuestsAsync(PointsEvents.AuctionChanged);
                await notifier.AllGuestsAsync(PointsEvents.WalletChanged);
                await notifier.AllGuestsAsync(PointsEvents.Notification);
            }
            await show.PointsAsync("auction");
        }
        return res;
    }

    async Task<dynamic> RaffleChanged(dynamic res)
    {
        if ((string)res.Status == "OK")
        {
            await notifier.AllGuestsAsync(PointsEvents.RaffleChanged);
            await notifier.AllGuestsAsync(PointsEvents.Notification);
            await show.PointsAsync("raffle");
        }
        return res;
    }

    static string Enc(string s) => WebUtility.HtmlEncode(s);

    static string Ext(string? type) => type switch
    {
        "image/webp" => ".webp",
        "audio/mp4" => ".m4a",
        "audio/webm" => ".webm",
        "audio/ogg" => ".ogg",
        "audio/mpeg" => ".mp3",
        "audio/wav" => ".wav",
        "audio/aac" => ".aac",
        _ => ".bin",
    };
}

/// <summary>
/// סוגר מכירות שהזמן שלהן נגמר (בדיקה כל שנייה). הסגירה עצמה פעם אחת בפרוצדורה, כך שגם סגירה ידנית במקביל בטוחה.
/// </summary>
internal sealed class AuctionTicker(IServiceScopeFactory scopes, IPointsNotifier notifier, IShowNotifier show, ILogger<AuctionTicker> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        while (await timer.WaitForNextTickAsync(stop))
        {
            try
            {
                using var scope = scopes.CreateScope();
                var repo = scope.ServiceProvider.GetRequiredService<AuctionsRepository>();
                foreach (var id in await repo.AuctionsDueAsync())
                {
                    var res = await repo.CloseAuctionAsync(id, force: false, admin: null);
                    if ((string)res.Status != "OK" || (bool)res.AlreadyClosed) continue;
                    await notifier.AllGuestsAsync(PointsEvents.AuctionChanged);
                    if (res.WinnerGuestId is int winner) await notifier.GuestAsync(winner, PointsEvents.WalletChanged, PointsEvents.Notification);
                    await show.PointsAsync("auction");
                    log.LogInformation("Auction {Id} closed", id);
                }
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "Auction ticker failed");
            }
        }
    }
}
