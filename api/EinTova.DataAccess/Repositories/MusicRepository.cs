using Dapper;
using EinTova.Models.Admin;
using EinTova.Models.Music;
using Microsoft.Data.SqlClient;

namespace EinTova.DataAccess.Repositories;

/// <summary>הגמר המוזיקלי: המצב החי, מענה, ופעולות המנהל. הזמנים והניקוד בפרוצדורות</summary>
internal sealed class MusicRepository(SqlConnection db) : RepositoryBase(db)
{
    /// <summary>guestId=null: למסך (בלי שדות אישיים, התשובות לפי הסדר)</summary>
    public async Task<MusicLive> GetLiveAsync(int? guestId)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetMusicLive, new { GuestId = guestId }, commandType: Sp);
        var state = await m.ReadFirstAsync<MusicLiveRow>();
        var options = (await m.ReadAsync<MusicOption>()).ToList();
        return new MusicLive(state, options);
    }

    public async Task<List<MusicQuestion>> GetQuestionsAsync()
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.MusicGetQuestions, commandType: Sp);
        var questions = (await m.ReadAsync<MusicQuestion>()).ToList();
        var options = (await m.ReadAsync<MusicQuestionOption>()).ToLookup(o => o.QuestionId);
        foreach (var q in questions) q.Options = options[q.QuestionId].ToList();
        return questions;
    }

    public Task<MusicCommandResult> IntroAsync() => Command(StoredProcedures.MusicIntro);
    public Task<MusicCommandResult> AskAsync(int questionId) => Command(StoredProcedures.MusicAsk, new { QuestionId = questionId });
    public Task<MusicCommandResult> HoldAsync(bool hold) => Command(StoredProcedures.MusicHold, new { Hold = hold });
    public Task<MusicCommandResult> RevealAsync() => Command(StoredProcedures.MusicReveal);
    public Task<MusicCommandResult> EndAsync() => Command(StoredProcedures.MusicEnd);

    /// <summary>מוחק את תשובות הגמר של השאלה. מחזיר כמה נמחקו</summary>
    public async Task<int> VoidAsync(int questionId) =>
        (await Db.QueryFirstAsync(StoredProcedures.MusicVoid, new { QuestionId = questionId }, commandType: Sp)).Removed;

    /// <summary>Status: OK | Disabled | NoGuest | NotActive | NotOpen | Closed | BadOption | AlreadyAnswered</summary>
    public Task<string> SubmitAsync(int guestId, int questionId, int optionId, bool viaPhone) =>
        Db.QueryFirstAsync<string>(StoredProcedures.MusicSubmit,
            new { GuestId = guestId, QuestionId = questionId, OptionId = optionId, ViaPhone = viaPhone }, commandType: Sp);

    public async Task<MusicStats> GetStatsAsync(int questionId)
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetMusicStats, new { QuestionId = questionId }, commandType: Sp);
        var head = await m.ReadFirstAsync();
        var picks = (await m.ReadAsync<MusicOptionPick>()).ToList();
        return new MusicStats((int)head.Answered, (int)head.Correct, picks);
    }

    public Task<MusicSettings> GetSettingsAsync() =>
        Db.QueryFirstAsync<MusicSettings>(StoredProcedures.GetMusicSettings, commandType: Sp);

    public Task<SaveResult> SaveSettingsAsync(MusicSettings s) =>
        Db.QueryFirstAsync<SaveResult>(StoredProcedures.AdminSaveMusicSettings,
            new { s.Enabled, s.DefaultMultiplier, s.IvrExtraSec }, commandType: Sp);

    Task<MusicCommandResult> Command(string sp, object? args = null) =>
        Db.QueryFirstAsync<MusicCommandResult>(sp, args, commandType: Sp);
}
