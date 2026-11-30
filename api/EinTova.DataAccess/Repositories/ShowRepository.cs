using Dapper;
using EinTova.Models.Admin;
using EinTova.Models.Show;
using Microsoft.Data.SqlClient;

namespace EinTova.DataAccess.Repositories;

/// <summary>החידון במצגת: אותן שאלות כמו במשחק בטלפון</summary>
internal sealed class ShowRepository(SqlConnection db) : RepositoryBase(db)
{
    public async Task<List<ShowQuizQuestion>> GetQuizAsync()
    {
        using var m = await Db.QueryMultipleAsync(StoredProcedures.GetShowQuiz, commandType: Sp);
        var questions = (await m.ReadAsync<ShowQuizQuestion>()).ToList();
        var options = (await m.ReadAsync<ShowQuizOption>()).ToLookup(o => o.QuestionId);
        return questions.Select(q => q with { Options = options[q.QuestionId].ToList() }).ToList();
    }

    public Task<ShowQuizStats> GetStatsAsync(int questionId) =>
        Db.QueryFirstAsync<ShowQuizStats>(StoredProcedures.GetShowQuizStats, new { QuestionId = questionId }, commandType: Sp);

    public Task<ShowOpening> GetOpeningAsync() =>
        Db.QueryFirstAsync<ShowOpening>(StoredProcedures.GetShowOpening, commandType: Sp);

    public Task<SaveResult> SaveOpeningAsync(string json) =>
        Db.QueryFirstAsync<SaveResult>(StoredProcedures.AdminSaveShowOpening, new { Json = json }, commandType: Sp);

    public async Task<List<ShowNarration>> GetNarrationsAsync() =>
        (await Db.QueryAsync<ShowNarration>(StoredProcedures.GetShowNarrations, commandType: Sp)).ToList();

    public Task<SaveResult> SaveNarrationAsync(string sceneKey, string? audioUrl, string? caption) =>
        Db.QueryFirstAsync<SaveResult>(StoredProcedures.AdminSaveShowNarration,
            new { SceneKey = sceneKey, AudioUrl = audioUrl, Caption = caption }, commandType: Sp);

    public async Task<List<ShowSlide>> GetSlidesAsync(bool activeOnly) =>
        (await Db.QueryAsync<ShowSlide>(StoredProcedures.GetShowSlides, new { ActiveOnly = activeOnly }, commandType: Sp)).ToList();

    public Task<SaveIdResult> SaveSlideAsync(string json) =>
        Db.QueryFirstAsync<SaveIdResult>(StoredProcedures.AdminSaveShowSlide, new { Json = json }, commandType: Sp);

    public Task<string> DeleteSlideAsync(int id) =>
        Db.QueryFirstAsync<string>(StoredProcedures.AdminDeleteShowSlide, new { Id = id }, commandType: Sp);

    public Task<string> ReorderSlidesAsync(string json) =>
        Db.QueryFirstAsync<string>(StoredProcedures.AdminReorderShowSlides, new { Json = json }, commandType: Sp);
}
