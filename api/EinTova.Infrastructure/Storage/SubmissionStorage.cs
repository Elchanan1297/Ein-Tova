namespace EinTova.Infrastructure.Storage;

/// <summary>
/// קבצי הגשות של מוזמנים (תמונה מוקטנת / הקלטה). תיקייה לכל קובץ ({key}/file).
/// מחוץ לתיקייה הציבורית: מוגשים רק דרך /api עם כתובת חתומה.
/// </summary>
public interface ISubmissionStorage
{
    Task SaveAsync(string key, byte[] data);
    Stream? Open(string key);
    Task DeleteAsync(string key);
}

public sealed class DiskSubmissionStorage(string root) : ISubmissionStorage
{
    const string FileName = "file";

    public async Task SaveAsync(string key, byte[] data)
    {
        var dir = Path.Combine(root, PathGuard.Safe(key));
        Directory.CreateDirectory(dir);
        await File.WriteAllBytesAsync(Path.Combine(dir, FileName), data);
    }

    public Stream? Open(string key)
    {
        var path = Path.Combine(root, PathGuard.Safe(key), FileName);
        return File.Exists(path) ? File.OpenRead(path) : null;
    }

    public Task DeleteAsync(string key)
    {
        var dir = Path.Combine(root, PathGuard.Safe(key));
        if (Directory.Exists(dir)) Directory.Delete(dir, recursive: true);
        return Task.CompletedTask;
    }
}
