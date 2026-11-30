-- עין טובה: גמר מוזיקלי "פסקול חייו של אבא" (docs/music-plan.md). בטוח להריץ שוב.
-- תוספתי בלבד: עמודה חדשה עם ברירת מחדל, טבלאות חדשות ו־CREATE OR ALTER. אין DROP / TRUNCATE / Seed של תוכן.
-- כל השאלות הקיימות נשארות Kind='Choice' והמשחק האישי לא משתנה (רק סינון כדי ששאלות שמע לא ייכנסו אליו).
-- הגמר הוא סבב חי: המנהל מפעיל שאלה, השמע מתנגן רק במסך, והטלפונים עונים מרגע פתיחת התשובות (OpensAt, נמדד בשרת).
-- ניקוד: נכונה = המכפיל (QuestionAudio.Multiplier, ריק = MusicDefaultMultiplier). Attempts.Score לא משתנה;
-- הלוח מחבר משחק + גמר דרך fn_PlayerStats. מהירות (גם בגמר, רק באפליקציה) נשארת שובר שוויון.
-- מוגדרות כאן מחדש (שינוי בהן מעכשיו רק כאן):
--   fn_EffectiveQuestionCount, usp_StartAttempt (002), usp_GetShowQuiz (016): רק Kind='Choice'
--   fn_FamilyStandings, usp_GetLeaderboard, usp_GetDashboard, usp_GetPublicConfig (018): ניקוד הגמר + MusicEnabled
--   usp_AdminListQuestions, usp_AdminSaveQuestion, usp_AdminDeleteQuestion (010): סוג ושדות שמע
--   usp_AdminGameStats (009), usp_AdminResetAttempt (002), usp_AdminDeleteGuest (011), usp_AdminResetAllAttempts (013)
--   usp_AdminSaveShowNarration (027): גם קריינות למסך המעבר של הגמר ('music')
-- קבצי השמע רק מההעלאה שלנו (/media/audio/...): מתנגנים בלי בעיות CORS ונשמרים במטמון של המסך.
-- לא כולל: usp_GetDashboardCharts (019) נשאר על המשחק הרגיל בלבד.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO

/* ===================== סכמה ===================== */
IF COL_LENGTH('dbo.Questions','Kind') IS NULL
  ALTER TABLE dbo.Questions ADD Kind VARCHAR(10) NOT NULL
    CONSTRAINT DF_Questions_Kind DEFAULT 'Choice'
    CONSTRAINT CK_Questions_Kind CHECK (Kind IN ('Choice','Audio'));
GO
/* שדות השמע של שאלה מוזיקלית (1:1). כותרת=Body, תשובות=Options, הסבר=Fact, זמן מענה=TimeLimitSec, סדר=SortOrder */
IF OBJECT_ID('dbo.QuestionAudio') IS NULL
CREATE TABLE dbo.QuestionAudio(
  QuestionId INT NOT NULL PRIMARY KEY REFERENCES dbo.Questions(QuestionId) ON DELETE CASCADE,
  AudioUrl NVARCHAR(400) NOT NULL,
  ClipStartSec DECIMAL(7,2) NOT NULL DEFAULT 0,
  ClipLenSec DECIMAL(6,2) NOT NULL DEFAULT 15,
  OpenAfterSec INT NOT NULL DEFAULT 5,          -- כמה שניות מתחילת הניגון עד שהתשובות נפתחות בטלפונים
  Multiplier INT NULL,                           -- NULL = MusicDefaultMultiplier
  RevealAudioUrl NVARCHAR(400) NULL,             -- NULL = אותו קובץ
  RevealStartSec DECIMAL(7,2) NULL,              -- NULL = ממשיכים מסוף הקטע
  RevealLenSec DECIMAL(6,2) NULL,                -- NULL = בלי ניגון אחרי החשיפה
  IsFinale BIT NOT NULL DEFAULT 0,               -- שאלת הסיום (אחת לכל היותר)
  CONSTRAINT CK_QuestionAudio_Values CHECK (ClipStartSec>=0 AND ClipLenSec>0 AND OpenAfterSec>=0
    AND (Multiplier IS NULL OR Multiplier BETWEEN 1 AND 10)
    AND (RevealStartSec IS NULL OR RevealStartSec>=0) AND (RevealLenSec IS NULL OR RevealLenSec>0)));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_QuestionAudio_OneFinale')
  CREATE UNIQUE INDEX UX_QuestionAudio_OneFinale ON dbo.QuestionAudio(IsFinale) WHERE IsFinale=1;
GO
/* מצב הגמר החי (שורה אחת). השרת אוכף ממנה את הזמנים. Seq עולה בכל שינוי */
IF OBJECT_ID('dbo.MusicLive') IS NULL
CREATE TABLE dbo.MusicLive(
  Id TINYINT NOT NULL PRIMARY KEY CONSTRAINT CK_MusicLive_One CHECK (Id=1),
  Phase VARCHAR(10) NOT NULL CONSTRAINT CK_MusicLive_Phase CHECK (Phase IN ('Idle','Intro','Asking','Revealed')),
  QuestionId INT NULL,
  PhaseAt DATETIME2 NOT NULL,
  OpensAt DATETIME2 NULL,      -- NULL בזמן השהיה לפני הפתיחה
  ClosesAt DATETIME2 NULL,
  HoldMs INT NULL,             -- בהשהיה: כמה נשאר עד הפתיחה
  Seq INT NOT NULL);
GO
IF NOT EXISTS(SELECT 1 FROM dbo.MusicLive)
  INSERT dbo.MusicLive(Id,Phase,PhaseAt,Seq) VALUES(1,'Idle',SYSUTCDATETIME(),0);
GO
/* תשובות הגמר. המפתח מונע מענה כפול. Points נקבע בשרת ברגע המענה */
IF OBJECT_ID('dbo.MusicAnswers') IS NULL
CREATE TABLE dbo.MusicAnswers(
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  QuestionId INT NOT NULL REFERENCES dbo.Questions(QuestionId),
  OptionId INT NOT NULL,
  AnsweredAt DATETIME2 NOT NULL,
  ResponseMs INT NOT NULL,     -- מרגע פתיחת התשובות
  IsCorrect BIT NOT NULL,
  Points INT NOT NULL,
  ViaPhone BIT NOT NULL DEFAULT 0,
  CONSTRAINT PK_MusicAnswers PRIMARY KEY(GuestId, QuestionId));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_MusicAnswers_Question')
  CREATE INDEX IX_MusicAnswers_Question ON dbo.MusicAnswers(QuestionId) INCLUDE(OptionId, IsCorrect);
GO
/* שאלות שכבר נחשפו: אי אפשר להפעיל שוב (התשובה ידועה) אלא אחרי "ביטול שאלה" */
IF OBJECT_ID('dbo.MusicRevealed') IS NULL
CREATE TABLE dbo.MusicRevealed(QuestionId INT NOT NULL PRIMARY KEY, RevealedAt DATETIME2 NOT NULL);
GO
MERGE dbo.Settings AS t USING (VALUES
 ('MusicEnabled',N'0',N'1 = הגמר המוזיקלי פעיל'),
 ('MusicDefaultMultiplier',N'2',N'מכפיל הניקוד בגמר כשלא נקבע בשאלה (1 עד 10)'),
 ('MusicIvrExtraSec',N'10',N'שניות נוספות למענה בגמר מהטלפון הכשר')
) AS s(k,v,n) ON t.SettingKey=s.k WHEN NOT MATCHED THEN INSERT(SettingKey,SettingValue,Note) VALUES(s.k,s.v,s.n);
GO

/* ===================== המשחק הרגיל: רק שאלות Choice ===================== */
CREATE OR ALTER FUNCTION dbo.fn_EffectiveQuestionCount() RETURNS INT AS
BEGIN
  DECLARE @active INT=(SELECT COUNT(*) FROM dbo.Questions q WHERE q.IsActive=1 AND q.Kind='Choice'
      AND (SELECT COUNT(*) FROM dbo.Options o WHERE o.QuestionId=q.QuestionId)>=2
      AND EXISTS(SELECT 1 FROM dbo.Options o WHERE o.QuestionId=q.QuestionId AND o.IsCorrect=1));
  DECLARE @req INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('QuestionCount')),0);
  RETURN CASE WHEN @req<=0 OR @req>@active THEN @active ELSE @req END;
END
GO
CREATE OR ALTER PROC dbo.usp_StartAttempt @GuestId INT AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF dbo.fn_IsGameOpen()=0 BEGIN SELECT 'Closed' AS Status; RETURN; END
  IF EXISTS(SELECT 1 FROM dbo.Attempts WHERE GuestId=@GuestId) BEGIN SELECT 'AlreadyStarted' AS Status; RETURN; END
  DECLARE @n INT=dbo.fn_EffectiveQuestionCount();
  IF @n=0 BEGIN SELECT 'NoQuestions' AS Status; RETURN; END
  BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.Attempts(GuestId,Total) VALUES(@GuestId,@n);
    DECLARE @a INT=SCOPE_IDENTITY();
    INSERT dbo.AttemptQuestions(AttemptId,Position,QuestionId)
    SELECT @a, ROW_NUMBER() OVER(ORDER BY NEWID()), q.QuestionId
    FROM (SELECT TOP (@n) QuestionId FROM dbo.Questions q WHERE q.IsActive=1 AND q.Kind='Choice'
          AND (SELECT COUNT(*) FROM dbo.Options o WHERE o.QuestionId=q.QuestionId)>=2
          AND EXISTS(SELECT 1 FROM dbo.Options o WHERE o.QuestionId=q.QuestionId AND o.IsCorrect=1)
          ORDER BY q.SortOrder, q.QuestionId) q;
    COMMIT;
    SELECT 'OK' AS Status, @a AS AttemptId, @n AS Total;
  END TRY
  BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK;
    IF ERROR_NUMBER() IN (2601,2627) BEGIN SELECT 'AlreadyStarted' AS Status; RETURN; END;
    THROW;
  END CATCH
END
GO
CREATE OR ALTER PROC dbo.usp_GetShowQuiz AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @n INT=dbo.fn_EffectiveQuestionCount();
  DECLARE @sec INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('SecondsPerQuestion')),20);
  SELECT TOP (@n) q.QuestionId, q.Body, q.ImageUrl, q.Fact, ISNULL(q.TimeLimitSec,@sec) AS TimeLimitSec
  INTO #q
  FROM dbo.Questions q
  WHERE q.IsActive=1 AND q.Kind='Choice'
    AND (SELECT COUNT(*) FROM dbo.Options o WHERE o.QuestionId=q.QuestionId)>=2
    AND EXISTS(SELECT 1 FROM dbo.Options o WHERE o.QuestionId=q.QuestionId AND o.IsCorrect=1)
  ORDER BY q.SortOrder, q.QuestionId;

  SELECT q.QuestionId, q.Body, q.ImageUrl, q.Fact, q.TimeLimitSec
  FROM #q q JOIN dbo.Questions s ON s.QuestionId=q.QuestionId
  ORDER BY s.SortOrder, s.QuestionId;

  SELECT o.QuestionId, o.OptionId, o.Body, o.IsCorrect
  FROM dbo.Options o JOIN #q q ON q.QuestionId=o.QuestionId
  ORDER BY o.QuestionId, o.SortOrder, o.OptionId;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminGameStats AS
BEGIN
  SET NOCOUNT ON;
  SELECT
    (SELECT COUNT(*) FROM dbo.Guests WHERE IsActive=1) AS Guests,
    (SELECT COUNT(*) FROM dbo.Attempts) AS Started,
    (SELECT COUNT(*) FROM dbo.Attempts WHERE FinishedAt IS NOT NULL) AS Finished,
    (SELECT CAST(ISNULL(AVG(CAST(Score AS FLOAT)),0) AS DECIMAL(9,2)) FROM dbo.Attempts WHERE FinishedAt IS NOT NULL) AS AvgScore,
    (SELECT COUNT(*) FROM dbo.Questions WHERE IsActive=1 AND Kind='Choice') AS ActiveQuestions,
    dbo.fn_IsGameOpen() AS IsOpen;
  SELECT q.QuestionId, q.SortOrder, q.Body,
    COUNT(aq.AnsweredAt) AS Answered,
    SUM(CASE WHEN aq.IsCorrect=1 THEN 1 ELSE 0 END) AS Correct,
    SUM(CASE WHEN aq.TimedOut=1 THEN 1 ELSE 0 END) AS TimedOut
  FROM dbo.Questions q LEFT JOIN dbo.AttemptQuestions aq ON aq.QuestionId=q.QuestionId AND aq.AnsweredAt IS NOT NULL
  WHERE q.IsActive=1 AND q.Kind='Choice'
  GROUP BY q.QuestionId, q.SortOrder, q.Body
  ORDER BY q.SortOrder, q.QuestionId;
END
GO

/* ===================== ניקוד: משחק + גמר ===================== */
/* לכל מוזמן שענה בגמר: כמה ענה, כמה צדק, נקודות, ומהירות (רק באפליקציה) */
CREATE OR ALTER FUNCTION dbo.fn_MusicStats() RETURNS TABLE AS RETURN
SELECT m.GuestId, COUNT(*) AS Answered,
  SUM(CASE WHEN m.IsCorrect=1 THEN 1 ELSE 0 END) AS Correct,
  SUM(m.Points) AS Points,
  ISNULL(SUM(CASE WHEN m.ViaPhone=0 THEN CAST(m.ResponseMs AS BIGINT) END),0) AS SpeedMs,
  SUM(CASE WHEN m.ViaPhone=0 THEN 1 ELSE 0 END) AS SpeedN,
  MAX(m.AnsweredAt) AS LastAnswerAt
FROM dbo.MusicAnswers m GROUP BY m.GuestId;
GO
/* לכל מוזמן ששיחק (במשחק או בגמר): Score = משחק + גמר. מקור הדירוג מעכשיו */
CREATE OR ALTER FUNCTION dbo.fn_PlayerStats() RETURNS TABLE AS RETURN
SELECT g.GuestId, t.AttemptId, t.Total, t.StartedAt, t.FinishedAt,
  CAST(ISNULL(t.ViaPhone,0) AS BIT) AS ViaPhone,
  ISNULL(t.Score,0) AS GameScore, ISNULL(m.Points,0) AS MusicScore, ISNULL(t.Score,0)+ISNULL(m.Points,0) AS Score,
  ISNULL(m.Answered,0) AS MusicAnswered,
  ISNULL(t.Answered,0)+ISNULL(m.Answered,0) AS Answered,
  ISNULL(t.Correct,0)+ISNULL(m.Correct,0) AS Correct,
  ISNULL(t.SpeedMs,0)+ISNULL(m.SpeedMs,0) AS SpeedMs,
  ISNULL(t.SpeedN,0)+ISNULL(m.SpeedN,0) AS SpeedN,
  CASE WHEN m.LastAnswerAt IS NULL OR t.LastAnswerAt>m.LastAnswerAt THEN t.LastAnswerAt ELSE m.LastAnswerAt END AS LastAnswerAt
FROM dbo.Guests g
LEFT JOIN dbo.fn_AttemptStats() t ON t.GuestId=g.GuestId
LEFT JOIN dbo.fn_MusicStats() m ON m.GuestId=g.GuestId
WHERE t.AttemptId IS NOT NULL OR m.GuestId IS NOT NULL;
GO
/* כמו ב־018, על fn_PlayerStats. Players = מי ששיחק במשחק או בגמר. נוסף MusicScore בסוף */
CREATE OR ALTER FUNCTION dbo.fn_FamilyStandings() RETURNS TABLE AS RETURN
WITH s AS(
  SELECT f.FamilyId, f.Name, f.SortOrder,
    COUNT(CASE WHEN g.IsActive=1 THEN 1 END) AS Guests,
    ISNULL(SUM(t.Score),0) AS TotalScore, COUNT(t.GuestId) AS Players, COUNT(t.FinishedAt) AS Finished,
    CAST(ISNULL(AVG(CAST(t.Score AS FLOAT)),0) AS DECIMAL(9,2)) AS AvgScore, MIN(t.FinishedAt) AS FirstFinish,
    ISNULL(SUM(t.Answered),0) AS Answered, ISNULL(SUM(t.Correct),0) AS Correct,
    CAST(SUM(t.SpeedMs)/NULLIF(SUM(t.SpeedN),0)/1000.0 AS DECIMAL(9,2)) AS AvgSec,
    ISNULL(SUM(t.MusicScore),0) AS MusicScore
  FROM dbo.Families f
  LEFT JOIN dbo.Guests g ON g.FamilyId=f.FamilyId
  LEFT JOIN dbo.fn_PlayerStats() t ON t.GuestId=g.GuestId
  GROUP BY f.FamilyId, f.Name, f.SortOrder),
d AS(
  SELECT *, CAST(CASE WHEN dbo.fn_Setting('LeaderboardRank')=N'Average' THEN AvgScore ELSE TotalScore END AS DECIMAL(9,2)) AS DisplayScore,
    CASE WHEN dbo.fn_Setting('LeaderboardRank')=N'Average' THEN 'Average' ELSE 'Total' END AS RankBy
  FROM s)
SELECT RANK() OVER(ORDER BY DisplayScore DESC, AvgScore DESC, CASE WHEN AvgSec IS NULL THEN 1 ELSE 0 END, AvgSec) AS Rnk, *
FROM d;
GO
/* תוצאה 1: משפחות. תוצאה 2: עשרת המובילים (סיימו את המשחק או ענו בגמר; בשוויון: המהיר קודם) */
CREATE OR ALTER PROC dbo.usp_GetLeaderboard AS
BEGIN
  SET NOCOUNT ON;
  SELECT Rnk, FamilyId, Name, TotalScore, Players, Finished, AvgScore, FirstFinish, DisplayScore, RankBy, AvgSec, MusicScore
  FROM dbo.fn_FamilyStandings()
  ORDER BY Rnk, Name;
  SELECT TOP 10 g.FullName, f.Name AS FamilyName, t.Score, ISNULL(t.Total,dbo.fn_EffectiveQuestionCount()) AS Total,
    CAST(t.SpeedMs/NULLIF(t.SpeedN,0)/1000.0 AS DECIMAL(9,2)) AS AvgSec, t.GameScore, t.MusicScore
  FROM dbo.fn_PlayerStats() t JOIN dbo.Guests g ON g.GuestId=t.GuestId JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  WHERE t.FinishedAt IS NOT NULL OR t.MusicAnswered>0
  ORDER BY t.Score DESC, CASE WHEN t.SpeedN=0 THEN 1 ELSE 0 END, CAST(t.SpeedMs AS FLOAT)/NULLIF(t.SpeedN,0), t.FinishedAt;
END
GO
/* כמו ב־018, ועוד MusicEnabled */
CREATE OR ALTER PROC dbo.usp_GetPublicConfig AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @n INT=dbo.fn_EffectiveQuestionCount();
  SELECT dbo.fn_IsGameOpen() AS IsOpen, dbo.fn_Setting('GameMode') AS GameMode,
    dbo.fn_Setting('OpensAt') AS OpensAt, dbo.fn_Setting('ClosesAt') AS ClosesAt,
    @n AS QuestionCount,
    ISNULL(TRY_CONVERT(INT,NULLIF(dbo.fn_Setting('FactsLabelCount'),'')),@n) AS FactsLabelCount,
    ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('SecondsPerQuestion')),20) AS SecondsPerQuestion,
    ISNULL(TRY_CONVERT(FLOAT,dbo.fn_Setting('VoiceChance')),0.34) AS VoiceChance,
    CAST(CASE WHEN dbo.fn_Setting('ResultsPublished')=N'1' THEN 1 ELSE 0 END AS BIT) AS ResultsPublished,
    CAST(CASE WHEN dbo.fn_Setting('MusicEnabled')=N'1' THEN 1 ELSE 0 END AS BIT) AS MusicEnabled;
END
GO
/* הדשבורד: 1) סיכום 2) משפחות 3) שחקנים 4) שאלות (כולל שאלות הגמר). כמו ב־018, על fn_PlayerStats.
   עמודות חדשות בסוף: MusicPlayers/MusicAnswers (סיכום), GameScore/MusicScore (שחקנים), MusicScore (משפחות), Kind (שאלות) */
CREATE OR ALTER PROC dbo.usp_GetDashboard @IncludeAll BIT=1 AS
BEGIN
  SET NOCOUNT ON;
  SELECT
    (SELECT COUNT(*) FROM dbo.Guests WHERE IsActive=1) AS Guests,
    COUNT(AttemptId) AS Started,
    COUNT(FinishedAt) AS Finished,
    ISNULL(SUM(CAST(ViaPhone AS INT)),0) AS PhonePlayers,
    ISNULL(SUM(Answered),0) AS Answers,
    CAST(ISNULL(100.0*SUM(Correct)/NULLIF(SUM(Answered),0),0) AS DECIMAL(5,1)) AS CorrectPct,
    CAST(SUM(SpeedMs)/NULLIF(SUM(SpeedN),0)/1000.0 AS DECIMAL(9,2)) AS AvgSec,
    CAST(ISNULL(AVG(CASE WHEN FinishedAt IS NOT NULL OR MusicAnswered>0 THEN CAST(Score AS FLOAT) END),0) AS DECIMAL(9,2)) AS AvgScore,
    dbo.fn_EffectiveQuestionCount() AS QuestionCount,
    dbo.fn_IsGameOpen() AS IsOpen,
    CAST(CASE WHEN dbo.fn_Setting('ResultsPublished')=N'1' THEN 1 ELSE 0 END AS BIT) AS Published,
    MAX(LastAnswerAt) AS LastAnswerAt,
    COUNT(CASE WHEN MusicAnswered>0 THEN 1 END) AS MusicPlayers,
    ISNULL(SUM(MusicAnswered),0) AS MusicAnswers
  FROM dbo.fn_PlayerStats();

  SELECT Rnk, FamilyId, Name, Guests, Players, Finished, TotalScore, AvgScore, DisplayScore, RankBy,
    Answered, Correct, CAST(ISNULL(100.0*Correct/NULLIF(Answered,0),0) AS DECIMAL(5,1)) AS CorrectPct, AvgSec, MusicScore
  FROM dbo.fn_FamilyStandings()
  ORDER BY Rnk, Name;

  ;WITH p AS(
    SELECT g.GuestId, g.FullName, f.FamilyId, f.Name AS FamilyName,
      CASE WHEN t.GuestId IS NULL THEN 'none' WHEN t.AttemptId IS NOT NULL AND t.FinishedAt IS NULL THEN 'playing' ELSE 'done' END AS Status,
      ISNULL(t.Answered,0) AS Answered, ISNULL(t.Total,dbo.fn_EffectiveQuestionCount()) AS Total, ISNULL(t.Score,0) AS Score,
      CAST(ISNULL(100.0*t.Correct/NULLIF(t.Answered,0),0) AS DECIMAL(5,1)) AS CorrectPct,
      CAST(t.SpeedMs/NULLIF(t.SpeedN,0)/1000.0 AS DECIMAL(9,2)) AS AvgSec,
      ISNULL(t.ViaPhone,0) AS ViaPhone, t.LastAnswerAt, t.GuestId AS PlayedId,
      ISNULL(t.GameScore,0) AS GameScore, ISNULL(t.MusicScore,0) AS MusicScore
    FROM dbo.Guests g JOIN dbo.Families f ON f.FamilyId=g.FamilyId
    LEFT JOIN dbo.fn_PlayerStats() t ON t.GuestId=g.GuestId
    WHERE (g.IsActive=1 OR t.GuestId IS NOT NULL) AND (@IncludeAll=1 OR t.GuestId IS NOT NULL))
  SELECT CASE WHEN PlayedId IS NULL THEN NULL
      ELSE RANK() OVER(ORDER BY CASE WHEN PlayedId IS NULL THEN 1 ELSE 0 END, Score DESC, CASE WHEN AvgSec IS NULL THEN 1 ELSE 0 END, AvgSec) END AS Rnk,
    GuestId, FullName, FamilyId, FamilyName, Status, Answered, Total, Score, CorrectPct, AvgSec, ViaPhone, LastAnswerAt, GameScore, MusicScore
  FROM p
  ORDER BY CASE WHEN PlayedId IS NULL THEN 1 ELSE 0 END, Score DESC, CASE WHEN AvgSec IS NULL THEN 1 ELSE 0 END, AvgSec, FullName;

  ;WITH ans AS(
    SELECT aq.QuestionId, aq.IsCorrect, a.GuestId,
      CASE WHEN a.ExtraSec=0 AND aq.OptionId IS NOT NULL AND aq.TimedOut=0
        THEN DATEDIFF_BIG(MILLISECOND,aq.ServedAt,aq.AnsweredAt) END AS Ms
    FROM dbo.AttemptQuestions aq JOIN dbo.Attempts a ON a.AttemptId=aq.AttemptId
    WHERE aq.AnsweredAt IS NOT NULL
    UNION ALL
    SELECT m.QuestionId, m.IsCorrect, m.GuestId, CASE WHEN m.ViaPhone=0 THEN CAST(m.ResponseMs AS BIGINT) END
    FROM dbo.MusicAnswers m),
  fast AS(
    SELECT QuestionId, GuestId, Ms, ROW_NUMBER() OVER(PARTITION BY QuestionId ORDER BY Ms) AS rn
    FROM ans WHERE IsCorrect=1 AND Ms IS NOT NULL)
  SELECT q.QuestionId, q.SortOrder, q.Body,
    COUNT(ans.QuestionId) AS Answered,
    ISNULL(SUM(CASE WHEN ans.IsCorrect=1 THEN 1 ELSE 0 END),0) AS Correct,
    CAST(ISNULL(100.0*SUM(CASE WHEN ans.IsCorrect=1 THEN 1 ELSE 0 END)/NULLIF(COUNT(ans.QuestionId),0),0) AS DECIMAL(5,1)) AS CorrectPct,
    CAST(AVG(CAST(ans.Ms AS FLOAT))/1000.0 AS DECIMAL(9,2)) AS AvgSec,
    MAX(g.FullName) AS FastestName, MAX(fm.Name) AS FastestFamily, CAST(MAX(fa.Ms)/1000.0 AS DECIMAL(9,2)) AS FastestSec,
    q.Kind
  FROM dbo.Questions q
  LEFT JOIN ans ON ans.QuestionId=q.QuestionId
  LEFT JOIN fast fa ON fa.QuestionId=q.QuestionId AND fa.rn=1
  LEFT JOIN dbo.Guests g ON g.GuestId=fa.GuestId
  LEFT JOIN dbo.Families fm ON fm.FamilyId=g.FamilyId
  WHERE q.IsActive=1 OR ans.QuestionId IS NOT NULL
  GROUP BY q.QuestionId, q.SortOrder, q.Body, q.Kind
  ORDER BY CASE WHEN q.Kind='Audio' THEN 1 ELSE 0 END, q.SortOrder, q.QuestionId;
END
GO

/* ===================== ניהול שאלות ===================== */
/* תוצאה 1: שאלות (כולל לא פעילות) + סוג ושדות שמע. תוצאה 2: תשובות */
CREATE OR ALTER PROC dbo.usp_AdminListQuestions AS
BEGIN
  SET NOCOUNT ON;
  SELECT q.QuestionId, q.SortOrder, q.Body, q.ImageUrl, q.Fact, q.TimeLimitSec, q.IsActive,
    CAST(CASE WHEN EXISTS(SELECT 1 FROM dbo.AttemptQuestions aq WHERE aq.QuestionId=q.QuestionId)
           OR EXISTS(SELECT 1 FROM dbo.MusicAnswers m WHERE m.QuestionId=q.QuestionId) THEN 1 ELSE 0 END AS BIT) AS InUse,
    q.Kind, a.AudioUrl, a.ClipStartSec, a.ClipLenSec, a.OpenAfterSec, a.Multiplier,
    a.RevealAudioUrl, a.RevealStartSec, a.RevealLenSec, ISNULL(a.IsFinale,0) AS IsFinale
  FROM dbo.Questions q LEFT JOIN dbo.QuestionAudio a ON a.QuestionId=q.QuestionId
  ORDER BY q.SortOrder, q.QuestionId;
  SELECT OptionId, QuestionId, Body, IsCorrect, SortOrder FROM dbo.Options ORDER BY QuestionId, SortOrder, OptionId;
END
GO
/* @Json: כמו ב־010, ועוד (לא חובה):
     "kind":"Choice"|"Audio"  (בלי kind: שאלה חדשה = Choice, קיימת שומרת את הסוג שלה)
     "audio":{"audioUrl":"/media/..","clipStartSec":0,"clipLenSec":15,"openAfterSec":5,"multiplier":null,
              "revealAudioUrl":null,"revealStartSec":null,"revealLenSec":null,"isFinale":false}
   מחזיר Status: OK | BadValue | NotFound, Field, QuestionId */
CREATE OR ALTER PROC dbo.usp_AdminSaveQuestion @Json NVARCHAR(MAX) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, CAST(NULL AS INT) AS QuestionId; RETURN; END

  DECLARE @qid INT, @body NVARCHAR(500), @img NVARCHAR(400), @fact NVARCHAR(600), @limit INT, @active BIT, @kind VARCHAR(10);
  SELECT @qid=questionId, @body=NULLIF(LTRIM(RTRIM(body)),N''), @img=NULLIF(LTRIM(RTRIM(imageUrl)),N''),
         @fact=NULLIF(LTRIM(RTRIM(fact)),N''), @limit=timeLimitSec, @active=ISNULL(isActive,1), @kind=NULLIF(LTRIM(RTRIM(kind)),'')
  FROM OPENJSON(@Json) WITH (questionId INT, body NVARCHAR(600), imageUrl NVARCHAR(500), fact NVARCHAR(700), timeLimitSec INT, isActive BIT, kind VARCHAR(20));

  DECLARE @oldKind VARCHAR(10)=(SELECT Kind FROM dbo.Questions WHERE QuestionId=@qid);
  SET @kind=COALESCE(@kind,@oldKind,'Choice');

  DECLARE @audio NVARCHAR(400), @cs DECIMAL(9,2), @cl DECIMAL(9,2), @oa INT, @mul INT,
          @raudio NVARCHAR(400), @rs DECIMAL(9,2), @rl DECIMAL(9,2), @fin BIT;
  SELECT @audio=NULLIF(LTRIM(RTRIM(audioUrl)),N''), @cs=ISNULL(clipStartSec,0), @cl=ISNULL(clipLenSec,15), @oa=ISNULL(openAfterSec,5),
         @mul=multiplier, @raudio=NULLIF(LTRIM(RTRIM(revealAudioUrl)),N''), @rs=revealStartSec, @rl=revealLenSec, @fin=ISNULL(isFinale,0)
  FROM OPENJSON(@Json,'$.audio') WITH (audioUrl NVARCHAR(500), clipStartSec DECIMAL(9,2), clipLenSec DECIMAL(9,2), openAfterSec INT,
       multiplier INT, revealAudioUrl NVARCHAR(500), revealStartSec DECIMAL(9,2), revealLenSec DECIMAL(9,2), isFinale BIT);

  DECLARE @o TABLE(n INT IDENTITY, OptionId INT NULL, Body NVARCHAR(200) NULL, IsCorrect BIT NOT NULL);
  INSERT @o(OptionId,Body,IsCorrect)
  SELECT optionId, NULLIF(LTRIM(RTRIM(body)),N''), ISNULL(isCorrect,0)
  FROM OPENJSON(@Json,'$.options') WITH (optionId INT, body NVARCHAR(300), isCorrect BIT);

  DECLARE @inUse BIT=CASE WHEN EXISTS(SELECT 1 FROM dbo.AttemptQuestions WHERE QuestionId=@qid)
                            OR EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE QuestionId=@qid) THEN 1 ELSE 0 END;

  DECLARE @field VARCHAR(30)=CASE
    WHEN @kind NOT IN ('Choice','Audio') THEN 'kind'
    WHEN @oldKind IS NOT NULL AND @kind<>@oldKind AND @inUse=1 THEN 'kind'   -- שאלה שנענתה לא מחליפה סוג
    WHEN @body IS NULL OR LEN(@body)>500 THEN 'body'
    WHEN LEN(@fact)>600 THEN 'fact'
    WHEN @limit IS NOT NULL AND @limit NOT BETWEEN 5 AND 300 THEN 'timeLimitSec'
    WHEN (SELECT COUNT(*) FROM @o) NOT BETWEEN 2 AND 6 THEN 'options'
    WHEN EXISTS(SELECT 1 FROM @o WHERE Body IS NULL OR LEN(Body)>200) THEN 'options'
    WHEN (SELECT COUNT(*) FROM @o WHERE IsCorrect=1)<>1 THEN 'correct'
    WHEN @kind='Audio' AND (@audio IS NULL OR LEN(@audio)>400 OR @audio NOT LIKE N'/media/audio/%') THEN 'audioUrl'
    WHEN @kind='Audio' AND @cs NOT BETWEEN 0 AND 36000 THEN 'clipStartSec'
    WHEN @kind='Audio' AND @cl NOT BETWEEN 1 AND 600 THEN 'clipLenSec'
    WHEN @kind='Audio' AND @oa NOT BETWEEN 0 AND 120 THEN 'openAfterSec'
    WHEN @kind='Audio' AND @mul IS NOT NULL AND @mul NOT BETWEEN 1 AND 10 THEN 'multiplier'
    WHEN @kind='Audio' AND (LEN(@raudio)>400 OR @raudio NOT LIKE N'/media/audio/%') THEN 'revealAudioUrl'
    WHEN @kind='Audio' AND @rs IS NOT NULL AND @rs NOT BETWEEN 0 AND 36000 THEN 'revealStartSec'
    WHEN @kind='Audio' AND @rl IS NOT NULL AND @rl NOT BETWEEN 1 AND 900 THEN 'revealLenSec'
  END;
  IF @field IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @field AS Field, @qid AS QuestionId; RETURN; END
  IF @qid IS NOT NULL AND @oldKind IS NULL
  BEGIN SELECT 'NotFound' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @qid AS QuestionId; RETURN; END

  BEGIN TRAN;
  IF @qid IS NULL
  BEGIN
    INSERT dbo.Questions(SortOrder,Body,ImageUrl,Fact,TimeLimitSec,IsActive,Kind)
    VALUES(ISNULL((SELECT MAX(SortOrder) FROM dbo.Questions),0)+1,@body,@img,@fact,@limit,@active,@kind);
    SET @qid=SCOPE_IDENTITY();
  END
  ELSE
    UPDATE dbo.Questions SET Body=@body,ImageUrl=@img,Fact=@fact,TimeLimitSec=@limit,IsActive=@active,Kind=@kind WHERE QuestionId=@qid;

  DELETE FROM dbo.Options WHERE QuestionId=@qid AND OptionId NOT IN (SELECT OptionId FROM @o WHERE OptionId IS NOT NULL);
  UPDATE dbo.Options SET IsCorrect=0 WHERE QuestionId=@qid;
  UPDATE x SET Body=o.Body, SortOrder=o.n FROM dbo.Options x JOIN @o o ON o.OptionId=x.OptionId WHERE x.QuestionId=@qid;
  INSERT dbo.Options(QuestionId,Body,IsCorrect,SortOrder) SELECT @qid,Body,0,n FROM @o
   WHERE OptionId IS NULL OR OptionId NOT IN (SELECT OptionId FROM dbo.Options WHERE QuestionId=@qid);
  UPDATE x SET IsCorrect=1 FROM dbo.Options x
   WHERE x.QuestionId=@qid AND x.SortOrder=(SELECT n FROM @o WHERE IsCorrect=1);

  IF @kind='Audio'
  BEGIN
    IF @fin=1 UPDATE dbo.QuestionAudio SET IsFinale=0 WHERE IsFinale=1 AND QuestionId<>@qid;   -- שאלת סיום אחת
    MERGE dbo.QuestionAudio AS t USING (SELECT @qid AS QuestionId) AS s ON t.QuestionId=s.QuestionId
    WHEN MATCHED THEN UPDATE SET AudioUrl=@audio, ClipStartSec=@cs, ClipLenSec=@cl, OpenAfterSec=@oa, Multiplier=@mul,
      RevealAudioUrl=@raudio, RevealStartSec=@rs, RevealLenSec=@rl, IsFinale=@fin
    WHEN NOT MATCHED THEN INSERT(QuestionId,AudioUrl,ClipStartSec,ClipLenSec,OpenAfterSec,Multiplier,RevealAudioUrl,RevealStartSec,RevealLenSec,IsFinale)
      VALUES(@qid,@audio,@cs,@cl,@oa,@mul,@raudio,@rs,@rl,@fin);
  END
  ELSE
    DELETE FROM dbo.QuestionAudio WHERE QuestionId=@qid;

  INSERT dbo.AdminAudit(Action,Details) VALUES('SaveQuestion',CONCAT(N'QuestionId=',@qid,N' Kind=',@kind));
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @qid AS QuestionId;
END
GO
/* שאלה שנענתה (במשחק או בגמר) לא נמחקת: Status=InUse, ואז אפשר רק להשבית */
CREATE OR ALTER PROC dbo.usp_AdminDeleteQuestion @QuestionId INT AS
BEGIN
  SET NOCOUNT ON;
  IF EXISTS(SELECT 1 FROM dbo.AttemptQuestions WHERE QuestionId=@QuestionId)
     OR EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE QuestionId=@QuestionId) BEGIN SELECT 'InUse' AS Status; RETURN; END
  DELETE FROM dbo.Questions WHERE QuestionId=@QuestionId;   -- QuestionAudio נמחק בקסקדה
  IF @@ROWCOUNT=0 BEGIN SELECT 'NotFound' AS Status; RETURN; END
  DELETE FROM dbo.MusicRevealed WHERE QuestionId=@QuestionId;
  INSERT dbo.AdminAudit(Action,Details) VALUES('DeleteQuestion',CONCAT(N'QuestionId=',@QuestionId));
  SELECT 'OK' AS Status;
END
GO

/* ===================== איפוס ומחיקה: גם תשובות הגמר ===================== */
CREATE OR ALTER PROC dbo.usp_AdminResetAttempt @GuestId INT AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  BEGIN TRAN;
  DELETE FROM dbo.Attempts WHERE GuestId=@GuestId;    -- AttemptQuestions נמחק בקסקדה
  DELETE FROM dbo.MusicAnswers WHERE GuestId=@GuestId;
  INSERT dbo.AdminAudit(Action,Details) VALUES('ResetAttempt',CONCAT(N'GuestId=',@GuestId));
  COMMIT;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminDeleteGuest @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  IF EXISTS(SELECT 1 FROM dbo.Attempts WHERE GuestId=@GuestId)
     OR EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE GuestId=@GuestId) BEGIN SELECT 'InUse' AS Status; RETURN; END
  DELETE FROM dbo.Guests WHERE GuestId=@GuestId;
  IF @@ROWCOUNT=0 BEGIN SELECT 'NotFound' AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details) VALUES('DeleteGuest',CONCAT(N'GuestId=',@GuestId));
  SELECT 'OK' AS Status;
END
GO
/* איפוס המשחק לכולם: ניסיונות + תשובות הגמר, והגמר חוזר להתחלה. השאלות והקבצים לא נמחקים */
CREATE OR ALTER PROC dbo.usp_AdminResetAllAttempts AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  BEGIN TRAN;
  DECLARE @n INT=(SELECT COUNT(*) FROM dbo.Attempts);
  DECLARE @m INT=(SELECT COUNT(*) FROM dbo.MusicAnswers);
  DELETE FROM dbo.Attempts;   -- AttemptQuestions נמחק בקסקדה
  DELETE FROM dbo.MusicAnswers;
  DELETE FROM dbo.MusicRevealed;
  UPDATE dbo.MusicLive SET Phase='Idle', QuestionId=NULL, PhaseAt=SYSUTCDATETIME(), OpensAt=NULL, ClosesAt=NULL, HoldMs=NULL, Seq=Seq+1;
  INSERT dbo.AdminAudit(Action,Details) VALUES('ResetAllAttempts',CONCAT(N'Count=',@n,N' Music=',@m));
  COMMIT;
  SELECT 'OK' AS Status, @n AS Reset, @m AS MusicReset;
END
GO

/* ===================== הגמר החי ===================== */
/* שאלות הגמר שמוכנות להפעלה (פעילות, 2+ תשובות, תשובה נכונה), לפי הסדר. למסך ולשלט בלבד: כולל התשובה הנכונה.
   תוצאה 1: שאלות. תוצאה 2: תשובות */
CREATE OR ALTER PROC dbo.usp_MusicGetQuestions AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @sec INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('SecondsPerQuestion')),20);
  DECLARE @mul INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('MusicDefaultMultiplier')),2);
  SELECT q.QuestionId, ROW_NUMBER() OVER(ORDER BY q.SortOrder, q.QuestionId) AS Position,
    q.Body, q.ImageUrl, q.Fact, ISNULL(q.TimeLimitSec,@sec) AS TimeLimitSec,
    a.AudioUrl, a.ClipStartSec, a.ClipLenSec, a.OpenAfterSec, ISNULL(a.Multiplier,@mul) AS Multiplier,
    ISNULL(a.RevealAudioUrl,a.AudioUrl) AS RevealAudioUrl, ISNULL(a.RevealStartSec,a.ClipStartSec+a.ClipLenSec) AS RevealStartSec,
    a.RevealLenSec, a.IsFinale,
    CAST(CASE WHEN EXISTS(SELECT 1 FROM dbo.MusicRevealed r WHERE r.QuestionId=q.QuestionId) THEN 1 ELSE 0 END AS BIT) AS Revealed,
    (SELECT COUNT(*) FROM dbo.MusicAnswers m WHERE m.QuestionId=q.QuestionId) AS Answered
  INTO #q
  FROM dbo.Questions q JOIN dbo.QuestionAudio a ON a.QuestionId=q.QuestionId
  WHERE q.IsActive=1 AND q.Kind='Audio'
    AND (SELECT COUNT(*) FROM dbo.Options o WHERE o.QuestionId=q.QuestionId)>=2
    AND EXISTS(SELECT 1 FROM dbo.Options o WHERE o.QuestionId=q.QuestionId AND o.IsCorrect=1);
  SELECT * FROM #q ORDER BY Position;
  SELECT o.QuestionId, o.OptionId, o.Body, o.IsCorrect
  FROM dbo.Options o JOIN #q q ON q.QuestionId=o.QuestionId
  ORDER BY o.QuestionId, o.SortOrder, o.OptionId;
END
GO
/* המצב החי. @GuestId=NULL למסך. בלי התשובה הנכונה ובלי התוצאה האישית עד החשיפה;
   התשובות עצמן נשלחות רק מרגע הפתיחה (OpensAt). RevealAt = מתי לחשוף אוטומטית (כולל זמן נוסף לטלפון כשר אם יש שחקני טלפון).
   תוצאה 1: מצב. תוצאה 2: תשובות (סדר אקראי קבוע למוזמן) */
CREATE OR ALTER PROC dbo.usp_GetMusicLive @GuestId INT=NULL AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  DECLARE @phase VARCHAR(10), @qid INT, @phaseAt DATETIME2, @opens DATETIME2, @closes DATETIME2, @hold INT, @seq INT;
  SELECT @phase=Phase, @qid=QuestionId, @phaseAt=PhaseAt, @opens=OpensAt, @closes=ClosesAt, @hold=HoldMs, @seq=Seq FROM dbo.MusicLive WHERE Id=1;
  DECLARE @rev BIT=CASE WHEN @phase='Revealed' THEN 1 ELSE 0 END;
  DECLARE @open BIT=CASE WHEN @phase='Asking' AND @opens IS NOT NULL AND @now>=@opens THEN 1 ELSE 0 END;
  DECLARE @grace INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GraceMs')),1500);
  DECLARE @ivr INT=CASE WHEN EXISTS(SELECT 1 FROM dbo.Attempts WHERE ExtraSec>0) OR EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE ViaPhone=1)
                        THEN ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('MusicIvrExtraSec')),10) ELSE 0 END;
  DECLARE @sec INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('SecondsPerQuestion')),20);
  DECLARE @mul INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('MusicDefaultMultiplier')),2);

  ;WITH ready AS(
    SELECT q.QuestionId, ROW_NUMBER() OVER(ORDER BY q.SortOrder, q.QuestionId) AS Position
    FROM dbo.Questions q JOIN dbo.QuestionAudio a ON a.QuestionId=q.QuestionId
    WHERE q.IsActive=1 AND q.Kind='Audio'
      AND (SELECT COUNT(*) FROM dbo.Options o WHERE o.QuestionId=q.QuestionId)>=2
      AND EXISTS(SELECT 1 FROM dbo.Options o WHERE o.QuestionId=q.QuestionId AND o.IsCorrect=1))
  SELECT
    CAST(CASE WHEN dbo.fn_Setting('MusicEnabled')=N'1' THEN 1 ELSE 0 END AS BIT) AS Enabled,
    @phase AS Phase, @seq AS Seq, @phaseAt AS PhaseAt, @now AS ServerNow,
    @qid AS QuestionId, (SELECT Position FROM ready WHERE QuestionId=@qid) AS Position, (SELECT COUNT(*) FROM ready) AS QuestionCount,
    q.Body, q.ImageUrl, ISNULL(a.Multiplier,@mul) AS Multiplier, ISNULL(a.IsFinale,0) AS IsFinale,
    ISNULL(q.TimeLimitSec,@sec) AS LimitSec, @opens AS OpensAt, @closes AS ClosesAt, @hold AS HoldMs,
    CASE WHEN @phase='Asking' AND @closes IS NOT NULL THEN DATEADD(MILLISECOND,@grace+@ivr*1000,@closes) END AS RevealAt,
    @open AS IsOpen,
    (SELECT COUNT(*) FROM dbo.MusicAnswers m WHERE m.QuestionId=@qid) AS Answered,
    CASE WHEN @rev=1 THEN (SELECT OptionId FROM dbo.Options WHERE QuestionId=@qid AND IsCorrect=1) END AS CorrectOptionId,
    CASE WHEN @rev=1 THEN q.Fact END AS Fact,
    my.OptionId AS MyOptionId,
    CASE WHEN @rev=1 THEN my.IsCorrect END AS MyIsCorrect,
    CASE WHEN @rev=1 THEN my.Points END AS MyPoints,
    (SELECT ISNULL(SUM(Points),0) FROM dbo.MusicAnswers m WHERE m.GuestId=@GuestId AND NOT (@qid IS NOT NULL AND m.QuestionId=@qid AND @rev=0)) AS MyMusicScore
  FROM (SELECT 1 AS x) one
  LEFT JOIN dbo.Questions q ON q.QuestionId=@qid
  LEFT JOIN dbo.QuestionAudio a ON a.QuestionId=@qid
  LEFT JOIN dbo.MusicAnswers my ON my.QuestionId=@qid AND my.GuestId=@GuestId;

  SELECT o.OptionId, o.Body FROM dbo.Options o
  WHERE o.QuestionId=@qid AND (@open=1 OR @rev=1)
  ORDER BY CASE WHEN @GuestId IS NULL THEN o.SortOrder ELSE CHECKSUM(CONCAT('m',@GuestId,'-',o.OptionId)) END, o.OptionId;
END
GO
/* מסך המעבר ("פסקול חייו של אבא") */
CREATE OR ALTER PROC dbo.usp_MusicIntro AS
BEGIN
  SET NOCOUNT ON;
  IF dbo.fn_Setting('MusicEnabled')<>N'1' BEGIN SELECT 'Disabled' AS Status, CAST(NULL AS INT) AS Seq; RETURN; END
  UPDATE dbo.MusicLive SET Phase='Intro', QuestionId=NULL, PhaseAt=SYSUTCDATETIME(), OpensAt=NULL, ClosesAt=NULL, HoldMs=NULL, Seq=Seq+1 WHERE Id=1;
  SELECT 'OK' AS Status, Seq FROM dbo.MusicLive WHERE Id=1;
END
GO
/* הפעלת שאלה: התשובות נפתחות אחרי OpenAfterSec ונסגרות אחרי TimeLimitSec מהפתיחה.
   Status: OK | Disabled | NotFound | AlreadyRevealed */
CREATE OR ALTER PROC dbo.usp_MusicAsk @QuestionId INT AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF dbo.fn_Setting('MusicEnabled')<>N'1' BEGIN SELECT 'Disabled' AS Status, CAST(NULL AS INT) AS Seq; RETURN; END
  DECLARE @sec INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('SecondsPerQuestion')),20);
  DECLARE @openAfter INT, @limit INT;
  SELECT @openAfter=a.OpenAfterSec, @limit=ISNULL(q.TimeLimitSec,@sec)
  FROM dbo.Questions q JOIN dbo.QuestionAudio a ON a.QuestionId=q.QuestionId
  WHERE q.QuestionId=@QuestionId AND q.IsActive=1 AND q.Kind='Audio'
    AND (SELECT COUNT(*) FROM dbo.Options o WHERE o.QuestionId=q.QuestionId)>=2
    AND EXISTS(SELECT 1 FROM dbo.Options o WHERE o.QuestionId=q.QuestionId AND o.IsCorrect=1);
  IF @openAfter IS NULL BEGIN SELECT 'NotFound' AS Status, CAST(NULL AS INT) AS Seq; RETURN; END
  IF EXISTS(SELECT 1 FROM dbo.MusicRevealed WHERE QuestionId=@QuestionId) BEGIN SELECT 'AlreadyRevealed' AS Status, CAST(NULL AS INT) AS Seq; RETURN; END
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  BEGIN TRAN;
  UPDATE dbo.MusicLive SET Phase='Asking', QuestionId=@QuestionId, PhaseAt=@now,
    OpensAt=DATEADD(SECOND,@openAfter,@now), ClosesAt=DATEADD(SECOND,@openAfter+@limit,@now), HoldMs=NULL, Seq=Seq+1 WHERE Id=1;
  INSERT dbo.AdminAudit(Action,Details) VALUES('MusicAsk',CONCAT(N'QuestionId=',@QuestionId));
  COMMIT;
  SELECT 'OK' AS Status, Seq FROM dbo.MusicLive WHERE Id=1;
END
GO
/* השהיה לפני פתיחת התשובות (@Hold=1) והמשך (@Hold=0). אחרי הפתיחה השעון לא נעצר (רק השמע במסך).
   Status: OK | NotHoldable */
CREATE OR ALTER PROC dbo.usp_MusicHold @Hold BIT AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  DECLARE @sec INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('SecondsPerQuestion')),20);
  IF @Hold=1
    UPDATE dbo.MusicLive SET HoldMs=DATEDIFF(MILLISECOND,@now,OpensAt), OpensAt=NULL, ClosesAt=NULL, Seq=Seq+1
    WHERE Id=1 AND Phase='Asking' AND OpensAt>@now;
  ELSE
    UPDATE l SET OpensAt=DATEADD(MILLISECOND,l.HoldMs,@now),
      ClosesAt=DATEADD(SECOND,ISNULL(q.TimeLimitSec,@sec),DATEADD(MILLISECOND,l.HoldMs,@now)), HoldMs=NULL, Seq=l.Seq+1
    FROM dbo.MusicLive l JOIN dbo.Questions q ON q.QuestionId=l.QuestionId
    WHERE l.Id=1 AND l.Phase='Asking' AND l.HoldMs IS NOT NULL;
  IF @@ROWCOUNT=0 BEGIN SELECT 'NotHoldable' AS Status, CAST(NULL AS INT) AS Seq; RETURN; END
  SELECT 'OK' AS Status, Seq FROM dbo.MusicLive WHERE Id=1;
END
GO
/* חשיפה: סוגר את המענה מיד (גם לפני סוף הזמן) ומחזיר את הסיכום. Status: OK | NotAsking */
CREATE OR ALTER PROC dbo.usp_MusicReveal AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @qid INT;
  BEGIN TRAN;
  UPDATE dbo.MusicLive SET @qid=QuestionId, Phase='Revealed', PhaseAt=@now,
    ClosesAt=CASE WHEN ClosesAt IS NULL OR ClosesAt>@now THEN @now ELSE ClosesAt END, HoldMs=NULL, Seq=Seq+1
  WHERE Id=1 AND Phase='Asking';
  IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotAsking' AS Status, CAST(NULL AS INT) AS Seq, CAST(NULL AS INT) AS QuestionId; RETURN; END
  IF NOT EXISTS(SELECT 1 FROM dbo.MusicRevealed WHERE QuestionId=@qid) INSERT dbo.MusicRevealed(QuestionId,RevealedAt) VALUES(@qid,@now);
  COMMIT;
  SELECT 'OK' AS Status, Seq, @qid AS QuestionId FROM dbo.MusicLive WHERE Id=1;
END
GO
/* סוף הגמר (או מעבר שקט בין שאלות): חוזרים ל־Idle */
CREATE OR ALTER PROC dbo.usp_MusicEnd AS
BEGIN
  SET NOCOUNT ON;
  UPDATE dbo.MusicLive SET Phase='Idle', QuestionId=NULL, PhaseAt=SYSUTCDATETIME(), OpensAt=NULL, ClosesAt=NULL, HoldMs=NULL, Seq=Seq+1 WHERE Id=1;
  SELECT 'OK' AS Status, Seq FROM dbo.MusicLive WHERE Id=1;
END
GO
/* ביטול שאלה תקולה: מוחק את תשובות הגמר שלה (רק לשאלה הזו) ומאפשר להפעיל אותה שוב. Status: OK, Removed */
CREATE OR ALTER PROC dbo.usp_MusicVoid @QuestionId INT AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  BEGIN TRAN;
  DELETE FROM dbo.MusicAnswers WHERE QuestionId=@QuestionId;
  DECLARE @n INT=@@ROWCOUNT;
  DELETE FROM dbo.MusicRevealed WHERE QuestionId=@QuestionId;
  UPDATE dbo.MusicLive SET Phase='Idle', QuestionId=NULL, PhaseAt=SYSUTCDATETIME(), OpensAt=NULL, ClosesAt=NULL, HoldMs=NULL, Seq=Seq+1
  WHERE Id=1 AND QuestionId=@QuestionId;
  INSERT dbo.AdminAudit(Action,Details) VALUES('MusicVoid',CONCAT(N'QuestionId=',@QuestionId,N' Removed=',@n));
  COMMIT;
  SELECT 'OK' AS Status, @n AS Removed;
END
GO
/* מענה. הזמן נמדד בשרת מ־OpensAt. Status: OK | Disabled | NoGuest | NotActive | NotOpen | Closed | BadOption | AlreadyAnswered.
   התוצאה (נכון/נקודות) לא חוזרת כאן: היא נחשפת דרך usp_GetMusicLive אחרי החשיפה */
CREATE OR ALTER PROC dbo.usp_MusicSubmit @GuestId INT, @QuestionId INT, @OptionId INT, @ViaPhone BIT=0 AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF dbo.fn_Setting('MusicEnabled')<>N'1' BEGIN SELECT 'Disabled' AS Status; RETURN; END
  IF NOT EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@GuestId AND IsActive=1) BEGIN SELECT 'NoGuest' AS Status; RETURN; END
  DECLARE @grace INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GraceMs')),1500);
  DECLARE @ivr INT=CASE WHEN @ViaPhone=1 THEN ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('MusicIvrExtraSec')),10) ELSE 0 END;
  DECLARE @mulDef INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('MusicDefaultMultiplier')),2);
  DECLARE @phase VARCHAR(10), @qid INT, @opens DATETIME2, @closes DATETIME2;
  BEGIN TRY
    BEGIN TRAN;
    -- נעילה משותפת: מענים במקביל לא חוסמים זה את זה, וחשיפה מחכה שיסיימו (אין מענה אחרי החשיפה)
    SELECT @phase=Phase, @qid=QuestionId, @opens=OpensAt, @closes=ClosesAt FROM dbo.MusicLive WITH (HOLDLOCK, ROWLOCK) WHERE Id=1;
    DECLARE @now DATETIME2=SYSUTCDATETIME();
    IF @phase<>'Asking' OR @qid IS NULL OR @qid<>@QuestionId BEGIN ROLLBACK; SELECT 'NotActive' AS Status; RETURN; END
    IF @opens IS NULL OR @now<DATEADD(MILLISECOND,-300,@opens) BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
    IF DATEDIFF_BIG(MILLISECOND,@closes,@now) > @grace+@ivr*1000 BEGIN ROLLBACK; SELECT 'Closed' AS Status; RETURN; END
    DECLARE @ok BIT=(SELECT IsCorrect FROM dbo.Options WHERE OptionId=@OptionId AND QuestionId=@qid);
    IF @ok IS NULL BEGIN ROLLBACK; SELECT 'BadOption' AS Status; RETURN; END
    DECLARE @mul INT=ISNULL((SELECT Multiplier FROM dbo.QuestionAudio WHERE QuestionId=@qid),@mulDef);
    INSERT dbo.MusicAnswers(GuestId,QuestionId,OptionId,AnsweredAt,ResponseMs,IsCorrect,Points,ViaPhone)
    VALUES(@GuestId,@qid,@OptionId,@now,
      CASE WHEN @now<@opens THEN 0 ELSE CAST(DATEDIFF_BIG(MILLISECOND,@opens,@now) AS INT) END,
      @ok, CASE WHEN @ok=1 THEN @mul ELSE 0 END, @ViaPhone);
    COMMIT;
    SELECT 'OK' AS Status;
  END TRY
  BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK;
    IF ERROR_NUMBER() IN (2601,2627) BEGIN SELECT 'AlreadyAnswered' AS Status; RETURN; END;
    THROW;
  END CATCH
END
GO
/* כמה ענו וכמה צדקו (למסך אחרי החשיפה). תוצאה 1: סיכום. תוצאה 2: לכל תשובה */
CREATE OR ALTER PROC dbo.usp_GetMusicStats @QuestionId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT COUNT(*) AS Answered, ISNULL(SUM(CASE WHEN IsCorrect=1 THEN 1 ELSE 0 END),0) AS Correct
  FROM dbo.MusicAnswers WHERE QuestionId=@QuestionId;
  SELECT o.OptionId, COUNT(m.GuestId) AS Picked
  FROM dbo.Options o LEFT JOIN dbo.MusicAnswers m ON m.QuestionId=o.QuestionId AND m.OptionId=o.OptionId
  WHERE o.QuestionId=@QuestionId GROUP BY o.OptionId, o.SortOrder ORDER BY o.SortOrder, o.OptionId;
END
GO

/* ===================== הגדרות הגמר ===================== */
CREATE OR ALTER PROC dbo.usp_GetMusicSettings AS
BEGIN
  SET NOCOUNT ON;
  SELECT CAST(CASE WHEN dbo.fn_Setting('MusicEnabled')=N'1' THEN 1 ELSE 0 END AS BIT) AS Enabled,
    ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('MusicDefaultMultiplier')),2) AS DefaultMultiplier,
    ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('MusicIvrExtraSec')),10) AS IvrExtraSec;
END
GO
/* Status: OK | BadValue, Field. כיבוי באמצע שאלה מחזיר את הגמר ל־Idle */
CREATE OR ALTER PROC dbo.usp_AdminSaveMusicSettings @Enabled BIT, @DefaultMultiplier INT, @IvrExtraSec INT AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF @DefaultMultiplier IS NULL OR @DefaultMultiplier NOT BETWEEN 1 AND 10 BEGIN SELECT 'BadValue' AS Status, 'defaultMultiplier' AS Field; RETURN; END
  IF @IvrExtraSec IS NULL OR @IvrExtraSec NOT BETWEEN 0 AND 120 BEGIN SELECT 'BadValue' AS Status, 'ivrExtraSec' AS Field; RETURN; END
  BEGIN TRAN;
  UPDATE dbo.Settings SET SettingValue=CASE WHEN @Enabled=1 THEN N'1' ELSE N'0' END WHERE SettingKey='MusicEnabled';
  UPDATE dbo.Settings SET SettingValue=CAST(@DefaultMultiplier AS NVARCHAR(10)) WHERE SettingKey='MusicDefaultMultiplier';
  UPDATE dbo.Settings SET SettingValue=CAST(@IvrExtraSec AS NVARCHAR(10)) WHERE SettingKey='MusicIvrExtraSec';
  IF ISNULL(@Enabled,0)=0
    UPDATE dbo.MusicLive SET Phase='Idle', QuestionId=NULL, PhaseAt=SYSUTCDATETIME(), OpensAt=NULL, ClosesAt=NULL, HoldMs=NULL, Seq=Seq+1
    WHERE Id=1 AND Phase<>'Idle';
  INSERT dbo.AdminAudit(Action,Details) VALUES('SaveMusicSettings',CONCAT(N'Enabled=',@Enabled,N' Mul=',@DefaultMultiplier,N' Ivr=',@IvrExtraSec));
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field;
END
GO

/* ===================== קריינות למסך המעבר (כמו ב־027, ועוד 'music') ===================== */
CREATE OR ALTER PROC dbo.usp_AdminSaveShowNarration @SceneKey VARCHAR(20), @AudioUrl NVARCHAR(400), @Caption NVARCHAR(400) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @AudioUrl=NULLIF(LTRIM(RTRIM(@AudioUrl)),N''); SET @Caption=NULLIF(LTRIM(RTRIM(@Caption)),N'');
  IF @SceneKey NOT IN ('welcome','leaderboard','greetings','quiz','winner','stats','goal','wall','auction','raffle','music')
  BEGIN SELECT 'BadValue' AS Status, 'sceneKey' AS Field; RETURN; END
  IF @AudioUrl IS NOT NULL AND @AudioUrl NOT LIKE N'/media/audio/%'
  BEGIN SELECT 'BadValue' AS Status, 'audioUrl' AS Field; RETURN; END

  IF @AudioUrl IS NULL
    DELETE dbo.ShowNarrations WHERE SceneKey=@SceneKey;
  ELSE
  BEGIN
    UPDATE dbo.ShowNarrations SET AudioUrl=@AudioUrl, Caption=@Caption, UpdatedAt=SYSUTCDATETIME() WHERE SceneKey=@SceneKey;
    IF @@ROWCOUNT=0 INSERT dbo.ShowNarrations(SceneKey,AudioUrl,Caption) VALUES(@SceneKey,@AudioUrl,@Caption);
  END
  INSERT dbo.AdminAudit(Action,Details) VALUES('SaveShowNarration',CONCAT(N'Scene=',@SceneKey,N' Audio=',ISNULL(@AudioUrl,N'-')));
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(20)) AS Field;
END
GO
