using System.Security.Cryptography;
using System.Text;
using EinTova.Business.Imaging;
using EinTova.Business.Photos;
using EinTova.Infrastructure.Storage;
using EinTova.Models.Points;
using SkiaSharp;

namespace EinTova.Business.Points;

/// <summary>שגיאת קובץ בהגשה (סוג / גודל). Code חוזר ללקוח, ההודעה בעברית</summary>
public sealed class SubmissionFileException(string code, string message) : Exception(message)
{
    public string Code { get; } = code;
}

/// <summary>
/// קבצים בהגשות: סוג לפי magic bytes (לא לפי סיומת), תמונה מקודדת מחדש ל־WebP (בלי EXIF/GPS, עד 1600px),
/// הקלטה נשמרת כמו שהיא (עד 3MB, כ־60 שניות). שם הקובץ נוצר בשרת. מוגשים בכתובת חתומה בלבד.
/// </summary>
public sealed class SubmissionFiles(ISubmissionStorage storage, byte[] signKey)
{
    public const long MaxImageBytes = 15 * 1024 * 1024, MaxAudioBytes = 3 * 1024 * 1024;
    const int MaxSide = 12000, DisplaySide = 1600;
    const long MaxPixels = 100_000_000;
    /// <summary>שתי תמונות במקביל לכל היותר (זיכרון בשרת קטן)</summary>
    static readonly SemaphoreSlim Gate = new(2, 2);

    public static SubmissionFiles Create(ISubmissionStorage storage, string jwtKey) =>
        new(storage, SHA256.HashData(Encoding.UTF8.GetBytes("submissions:" + jwtKey)));

    public async Task<SubmissionMedia> SaveImageAsync(byte[] data)
    {
        if (data.Length == 0 || data.Length > MaxImageBytes) throw new SubmissionFileException("TooBig", "התמונה גדולה מדי");
        var type = PhotoProcessor.DetectType(data);
        if (type == "image/heic") throw new SubmissionFileException("BadType", "תמונת HEIC לא נתמכת. נסו לבחור שוב מהגלריה");
        if (type is null) throw new SubmissionFileException("BadType", "הקובץ אינו תמונה");

        byte[] webp;
        await Gate.WaitAsync();
        try
        {
            using var codec = SKCodec.Create(new MemoryStream(data)) ?? throw new SubmissionFileException("BadType", "לא הצלחנו לקרוא את התמונה");
            var info = codec.Info;
            if (info.Width > MaxSide || info.Height > MaxSide || (long)info.Width * info.Height > MaxPixels)
                throw new SubmissionFileException("TooBig", "התמונה גדולה מדי");
            using var decoded = SKBitmap.Decode(codec) ?? throw new SubmissionFileException("BadType", "לא הצלחנו לקרוא את התמונה");
            using var rotated = ImageTools.NeedsRotation(codec.EncodedOrigin) ? ImageTools.Orient(decoded, codec.EncodedOrigin) : null;
            webp = ImageTools.Encode(ImageTools.Fit(rotated ?? decoded, DisplaySide), SKEncodedImageFormat.Webp, 82, dispose: true);
        }
        finally
        {
            Gate.Release();
        }
        var key = Guid.NewGuid().ToString("N");
        await storage.SaveAsync(key, webp);
        return new SubmissionMedia("image", key, "image/webp");
    }

    public async Task<SubmissionMedia> SaveAudioAsync(byte[] data)
    {
        if (data.Length == 0 || data.Length > MaxAudioBytes) throw new SubmissionFileException("TooBig", "ההקלטה ארוכה מדי (עד דקה)");
        var type = DetectAudio(data) ?? throw new SubmissionFileException("BadType", "הקובץ אינו הקלטה");
        var key = Guid.NewGuid().ToString("N");
        await storage.SaveAsync(key, data);
        return new SubmissionMedia("audio", key, type);
    }

    public Stream? Open(string key) => storage.Open(key);

    public Task DeleteAsync(string key) => storage.DeleteAsync(key);

    static string? DetectAudio(ReadOnlySpan<byte> h)
    {
        if (h.Length >= 12 && h[4..8].SequenceEqual("ftyp"u8)) return "audio/mp4";                     // ספארי (m4a/aac)
        if (h.Length >= 4 && h[0] == 0x1A && h[1] == 0x45 && h[2] == 0xDF && h[3] == 0xA3) return "audio/webm"; // כרום
        if (h.Length >= 4 && h[..4].SequenceEqual("OggS"u8)) return "audio/ogg";
        if (h.Length >= 3 && h[..3].SequenceEqual("ID3"u8)) return "audio/mpeg";
        if (h.Length >= 12 && h[..4].SequenceEqual("RIFF"u8) && h[8..12].SequenceEqual("WAVE"u8)) return "audio/wav";
        if (h.Length >= 2 && h[0] == 0xFF && (h[1] & 0xF6) == 0xF0) return "audio/aac";                  // ADTS
        if (h.Length >= 2 && h[0] == 0xFF && (h[1] & 0xE0) == 0xE0) return "audio/mpeg";
        return null;
    }

    // ---------- כתובות חתומות (<img>/<audio> לא שולחים JWT) ----------

    public string Url(int submissionId)
    {
        var exp = new DateTimeOffset(DateTime.UtcNow.Date.AddDays(2), TimeSpan.Zero).ToUnixTimeSeconds();
        return $"/api/submissions/{submissionId}/media?e={exp}&s={Sign(submissionId, exp)}";
    }

    public bool IsValid(int submissionId, long exp, string? sig) =>
        exp > DateTimeOffset.UtcNow.ToUnixTimeSeconds() && sig is not null &&
        CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(Sign(submissionId, exp)), Encoding.ASCII.GetBytes(sig));

    string Sign(int id, long exp)
    {
        var mac = HMACSHA256.HashData(signKey, Encoding.UTF8.GetBytes($"{id}:{exp}"));
        return Convert.ToBase64String(mac, 0, 16).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }
}
