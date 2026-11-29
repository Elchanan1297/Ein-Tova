-- עין טובה: נקודות ומשימות (שלב א׳), פרוצדורות. להריץ אחרי 022. בטוח להריץ שוב.
-- כל שינוי בנקודות עובר ב־usp_PointsPost בתוך טרנזקציה של מי שקורא לה:
-- נעילת הארנק (UPDLOCK), בדיקת IdempotencyKey, חיוב רק אם יש יתרה פנויה, תנועה עם BalanceAfter.
-- אף פרוצדורה של המשחק לא משתנה כאן.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO

/* ===== עזר ===== */
CREATE OR ALTER FUNCTION dbo.fn_UtcFromIso(@s NVARCHAR(40)) RETURNS DATETIME2 AS
BEGIN
  -- "2026-12-01T10:00:00Z" / "...+02:00" / בלי אזור (= UTC)
  RETURN CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET, NULLIF(LTRIM(RTRIM(@s)),N'')), '+00:00') AS DATETIME2);
END
GO
CREATE OR ALTER FUNCTION dbo.fn_FlagOn(@k VARCHAR(50)) RETURNS BIT AS
BEGIN
  RETURN CASE WHEN dbo.fn_Setting(@k)=N'1' THEN 1 ELSE 0 END;
END
GO
/* בחלון "מושהה" (למשל שבת) אי אפשר להגיש */
CREATE OR ALTER FUNCTION dbo.fn_PointsPaused() RETURNS BIT AS
BEGIN
  DECLARE @j NVARCHAR(400)=dbo.fn_Setting('PointsPausedWindows'), @now DATETIME2=SYSUTCDATETIME();
  IF @j IS NULL OR ISJSON(@j)<>1 RETURN 0;
  RETURN CASE WHEN EXISTS(
    SELECT 1 FROM OPENJSON(@j) WITH(f NVARCHAR(40) '$.from', t NVARCHAR(40) '$.to') w
    WHERE @now >= dbo.fn_UtcFromIso(w.f) AND @now < dbo.fn_UtcFromIso(w.t)) THEN 1 ELSE 0 END;
END
GO
/* המשימות שהמוזמן רשאי לראות (פעילות, בקהל היעד). בלי בדיקת זמן */
CREATE OR ALTER FUNCTION dbo.fn_GuestMissions(@GuestId INT) RETURNS TABLE AS RETURN
SELECT m.* FROM dbo.Missions m
WHERE m.IsActive=1
  AND EXISTS(SELECT 1 FROM dbo.Guests g WHERE g.GuestId=@GuestId AND g.IsActive=1)
  AND (NOT EXISTS(SELECT 1 FROM dbo.MissionAssignments a WHERE a.MissionId=m.MissionId)
       OR EXISTS(SELECT 1 FROM dbo.MissionAssignments a JOIN dbo.Guests g ON g.GuestId=@GuestId
                 WHERE a.MissionId=m.MissionId AND (a.GuestId=@GuestId OR a.FamilyId=g.FamilyId)));
GO
/* ניקוד למשימה (כולל מכפיל) */
CREATE OR ALTER FUNCTION dbo.fn_MissionPoints(@Points INT, @Multiplier DECIMAL(4,2)) RETURNS INT AS
BEGIN
  RETURN CAST(ROUND(@Points*@Multiplier,0) AS INT);
END
GO
/* אימות תוכן הגשה לפי סוג הקלט. NULL = תקין */
CREATE OR ALTER FUNCTION dbo.fn_MissionInputError(@InputType VARCHAR(20), @Config NVARCHAR(MAX), @Text NVARCHAR(2000), @MediaKind VARCHAR(10))
RETURNS VARCHAR(20) AS
BEGIN
  DECLARE @cfg NVARCHAR(MAX)=CASE WHEN ISJSON(@Config)=1 THEN @Config END;
  DECLARE @max INT=COALESCE(TRY_CONVERT(INT,JSON_VALUE(@cfg,'$.maxLength')), TRY_CONVERT(INT,dbo.fn_Setting('MissionMaxTextLength')), 1000);
  DECLARE @len INT=LEN(ISNULL(@Text,N''));
  IF @InputType='ShortText' AND (@len=0 OR @len>CASE WHEN @max<200 THEN @max ELSE 200 END) RETURN 'BadText';
  IF @InputType='LongText' AND (@len=0 OR @len>@max) RETURN 'BadText';
  IF @InputType='SongLink' AND (@len>500 OR NOT (@Text LIKE N'https://%' OR @Text LIKE N'http://%')) RETURN 'BadLink';
  IF @InputType='Choice' AND NOT EXISTS(SELECT 1 FROM OPENJSON(@cfg,'$.choices') WHERE [value]=@Text) RETURN 'BadChoice';
  IF @InputType IN ('Image','Audio') AND ISNULL(@MediaKind,'')<>LOWER(@InputType) RETURN 'BadMedia';
  IF @InputType IN ('AutoDetected') RETURN 'NotManual';
  RETURN NULL;
END
GO

/* ===== הליבה: תנועה אחת בארנק. רק בתוך טרנזקציה פתוחה =====
   @Status: OK | Duplicate (התנועה כבר קיימת, @TxnId שלה) | Insufficient (אין יתרה פנויה) */
CREATE OR ALTER PROC dbo.usp_PointsPost
  @GuestId INT, @Type VARCHAR(30), @Amount INT, @SourceType VARCHAR(30), @SourceId INT,
  @Key VARCHAR(100), @Counts BIT, @Description NVARCHAR(300), @AdminName NVARCHAR(50)=NULL, @ReversalOfId INT=NULL,
  @TxnId INT OUTPUT, @Status VARCHAR(20) OUTPUT
AS
BEGIN
  SET NOCOUNT ON;
  IF @@TRANCOUNT=0 THROW 50001, 'usp_PointsPost must run inside a transaction', 1;
  IF @Amount=0 THROW 50002, 'Amount must not be zero', 1;
  SET @TxnId=NULL;

  -- ארנק: יצירה פעם אחת, ונעילת השורה עד סוף הטרנזקציה (כל הפעולות על אותו ארנק בתור)
  IF NOT EXISTS(SELECT 1 FROM dbo.PointWallets WITH (UPDLOCK,HOLDLOCK) WHERE GuestId=@GuestId)
    INSERT dbo.PointWallets(GuestId) VALUES(@GuestId);
  DECLARE @lock INT=(SELECT Balance FROM dbo.PointWallets WITH (UPDLOCK,ROWLOCK) WHERE GuestId=@GuestId);

  SELECT @TxnId=TxnId FROM dbo.PointTransactions WHERE IdempotencyKey=@Key;
  IF @TxnId IS NULL AND @SourceType IN ('Submission','AutoMission')
    SELECT @TxnId=TxnId FROM dbo.PointTransactions WHERE GuestId=@GuestId AND SourceType=@SourceType AND SourceId=@SourceId AND Type=@Type;
  IF @TxnId IS NOT NULL BEGIN SET @Status='Duplicate'; RETURN; END

  DECLARE @after TABLE(b INT);
  UPDATE dbo.PointWallets
     SET Balance=Balance+@Amount,
         TotalEarned=TotalEarned+CASE WHEN @Counts=1 THEN @Amount ELSE 0 END,
         UpdatedAt=SYSUTCDATETIME()
  OUTPUT inserted.Balance INTO @after
  WHERE GuestId=@GuestId AND (@Amount>0 OR Balance-Reserved >= -@Amount);
  IF @@ROWCOUNT=0 BEGIN SET @Status='Insufficient'; RETURN; END

  INSERT dbo.PointTransactions(GuestId,Type,Amount,BalanceAfter,SourceType,SourceId,IdempotencyKey,CountsTowardGoal,Description,AdminName,ReversalOfId)
  VALUES(@GuestId,@Type,@Amount,(SELECT b FROM @after),@SourceType,@SourceId,@Key,@Counts,@Description,@AdminName,@ReversalOfId);
  SET @TxnId=SCOPE_IDENTITY();
  SET @Status='OK';
END
GO

/* ===== פרסום (נפרד מאישור). רק בתוך טרנזקציה, רק להגשה שאושרה ===== */
CREATE OR ALTER PROC dbo.usp_SubmissionSetVisibilityCore @SubmissionId INT, @Visibility VARCHAR(10), @PublishAt DATETIME2, @Admin NVARCHAR(50) AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  UPDATE dbo.ContentPublications SET UnpublishedAt=@now WHERE SubmissionId=@SubmissionId AND UnpublishedAt IS NULL;
  UPDATE dbo.MissionSubmissions
     SET Visibility=@Visibility,
         PublishAt=CASE WHEN @Visibility='Private' THEN NULL ELSE @PublishAt END,
         PublishedAt=CASE WHEN @Visibility='Private' THEN NULL ELSE ISNULL(@PublishAt,@now) END,
         UpdatedAt=@now
  WHERE SubmissionId=@SubmissionId;
  IF @Visibility<>'Private'
    INSERT dbo.ContentPublications(SubmissionId,Target,PublishedBy,PublishedAt) VALUES(@SubmissionId,@Visibility,@Admin,ISNULL(@PublishAt,@now));
END
GO

/* ===== אישור הגשה: נקודות + בונוס + עדכון + היסטוריה + התראה. רק בתוך טרנזקציה =====
   @Status: OK | NotPending | NotFound */
CREATE OR ALTER PROC dbo.usp_SubmissionApproveCore
  @SubmissionId INT, @Admin NVARCHAR(50), @Bonus INT, @Visibility VARCHAR(10), @Note NVARCHAR(500), @Auto BIT,
  @Status VARCHAR(20) OUTPUT, @Amount INT OUTPUT, @GuestId INT OUTPUT
AS
BEGIN
  SET NOCOUNT ON;
  IF @@TRANCOUNT=0 THROW 50001, 'usp_SubmissionApproveCore must run inside a transaction', 1;
  DECLARE @st VARCHAR(20), @pts INT, @title NVARCHAR(120), @attempt INT, @txn INT, @ps VARCHAR(20), @now DATETIME2=SYSUTCDATETIME();
  SET @Amount=0; SET @GuestId=NULL;
  SELECT @GuestId=s.GuestId, @st=s.Status, @attempt=s.Attempt, @title=m.Title, @pts=dbo.fn_MissionPoints(m.Points,m.Multiplier)
  FROM dbo.MissionSubmissions s WITH (UPDLOCK,ROWLOCK) JOIN dbo.Missions m ON m.MissionId=s.MissionId
  WHERE s.SubmissionId=@SubmissionId;
  IF @st IS NULL BEGIN SET @Status='NotFound'; RETURN; END
  IF @st<>'PendingApproval' BEGIN SET @Status='NotPending'; RETURN; END

  DECLARE @k VARCHAR(100)=CONCAT('submission:',@SubmissionId,':grant');
  IF @pts>0
  BEGIN
    EXEC dbo.usp_PointsPost @GuestId,'MissionReward',@pts,'Submission',@SubmissionId,@k,1,@title,@Admin,NULL,@txn OUTPUT,@ps OUTPUT;
    IF @ps='OK' SET @Amount+=@pts;
  END
  SET @Bonus=CASE WHEN @Bonus>0 THEN @Bonus ELSE 0 END;
  IF @Bonus>0
  BEGIN
    SET @k=CONCAT('submission:',@SubmissionId,':bonus');
    DECLARE @bd NVARCHAR(300)=LEFT(CONCAT(N'בונוס: ',@title),300);
    EXEC dbo.usp_PointsPost @GuestId,'AdminBonus',@Bonus,'Submission',@SubmissionId,@k,1,@bd,@Admin,NULL,@txn OUTPUT,@ps OUTPUT;
    IF @ps='OK' SET @Amount+=@Bonus;
  END

  UPDATE dbo.MissionSubmissions
     SET Status='Approved', PointsAwarded=@pts, BonusPoints=@Bonus, ReviewerNote=@Note,
         ReviewedBy=@Admin, ReviewedAt=@now, LockedBy=NULL, LockedUntil=NULL, UpdatedAt=@now
  WHERE SubmissionId=@SubmissionId;
  INSERT dbo.MissionSubmissionReviews(SubmissionId,Attempt,Decision,Note,AdminName)
  VALUES(@SubmissionId,@attempt,CASE WHEN @Auto=1 THEN 'AutoApprove' ELSE 'Approve' END,@Note,@Admin);
  IF ISNULL(@Visibility,'Private')<>'Private'
    EXEC dbo.usp_SubmissionSetVisibilityCore @SubmissionId,@Visibility,NULL,@Admin;

  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
  VALUES(@GuestId,'SubmissionApproved',N'אושר, תודה!',
    CASE WHEN @Amount>0 THEN CONCAT(N'קיבלת ',@Amount,N' נקודות על "',@title,N'"') ELSE CONCAT(N'"',@title,N'" אושר') END,
    N'/me');
  SET @Status='OK';
END
GO

/* ===== מוזמן: הגדרות ציבוריות של הנקודות (ממוזג ל־/api/config) ===== */
CREATE OR ALTER PROC dbo.usp_GetPointsConfig AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @p BIT=dbo.fn_FlagOn('PointsEnabled');
  SELECT @p AS PointsEnabled,
    CAST(@p & dbo.fn_FlagOn('MissionsEnabled') AS BIT) AS MissionsEnabled,
    CAST(@p & dbo.fn_FlagOn('PointsLeaderboardEnabled') AS BIT) AS LeaderboardEnabled,
    ISNULL(dbo.fn_Setting('PointsCurrencyName'),N'נקודות טובות') AS CurrencyName,
    dbo.fn_PointsPaused() AS Paused;
END
GO

/* ===== מוזמן: משימות עם המצב האישי =====
   State: Available | Pending | Revision | Done | Locked (עוד לא נפתחה) | Closed | Full | Auto (מתקבלת לבד) */
CREATE OR ALTER FUNCTION dbo.fn_GuestMissionState(@GuestId INT) RETURNS TABLE AS RETURN
WITH x AS(
  SELECT m.MissionId, m.Title, m.Description, m.Icon, m.ImageUrl, m.Kind, m.InputType, m.RequiresApproval, m.AutoEvent,
    m.OpensAt, m.ClosesAt, m.MaxPerParticipant, m.MaxTotal, m.Multiplier, m.SortOrder, m.IsSecret, m.ConfigJson,
    dbo.fn_MissionPoints(m.Points,m.Multiplier) AS Points,
    u.Used, u.Approved, l.SubmissionId AS LastSubmissionId, l.Status AS LastStatus, l.ReviewerNote AS LastNote,
    CASE WHEN m.MaxTotal IS NULL THEN 0 ELSE (SELECT COUNT(*) FROM dbo.MissionSubmissions t
      WHERE t.MissionId=m.MissionId AND t.Status IN ('PendingApproval','Approved','RequiresRevision')) END AS TotalUsed,
    CASE WHEN EXISTS(SELECT 1 FROM dbo.PointTransactions p WHERE p.GuestId=@GuestId AND p.SourceType='AutoMission' AND p.SourceId=m.MissionId)
      THEN 1 ELSE 0 END AS AutoDone
  FROM dbo.fn_GuestMissions(@GuestId) m
  OUTER APPLY (SELECT
      SUM(CASE WHEN s.Status IN ('PendingApproval','Approved','RequiresRevision') THEN 1 ELSE 0 END) AS Used,
      SUM(CASE WHEN s.Status='Approved' THEN 1 ELSE 0 END) AS Approved
    FROM dbo.MissionSubmissions s WHERE s.MissionId=m.MissionId AND s.GuestId=@GuestId) u
  OUTER APPLY (SELECT TOP 1 s.SubmissionId, s.Status, s.ReviewerNote FROM dbo.MissionSubmissions s
    WHERE s.MissionId=m.MissionId AND s.GuestId=@GuestId ORDER BY s.SubmissionId DESC) l
  WHERE m.Kind IN ('Manual','Auto')
    AND NOT (m.IsSecret=1 AND m.OpensAt > SYSUTCDATETIME()))
SELECT x.*,
  CASE
    WHEN x.Kind='Auto' THEN CASE WHEN x.AutoDone=1 THEN 'Done' WHEN x.ClosesAt<=SYSUTCDATETIME() THEN 'Closed' ELSE 'Auto' END
    WHEN x.LastStatus='PendingApproval' THEN 'Pending'
    WHEN x.LastStatus='RequiresRevision' THEN CASE WHEN x.ClosesAt<=SYSUTCDATETIME() THEN 'Closed' ELSE 'Revision' END
    WHEN ISNULL(x.Used,0) >= x.MaxPerParticipant THEN 'Done'
    WHEN x.OpensAt > SYSUTCDATETIME() THEN 'Locked'
    WHEN x.ClosesAt <= SYSUTCDATETIME() THEN CASE WHEN ISNULL(x.Approved,0)>0 THEN 'Done' ELSE 'Closed' END
    WHEN x.MaxTotal IS NOT NULL AND x.TotalUsed >= x.MaxTotal THEN 'Full'
    ELSE 'Available' END AS State
FROM x;
GO
CREATE OR ALTER PROC dbo.usp_GetMissions @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT MissionId, Title, Description, Icon, ImageUrl, Kind, InputType, RequiresApproval, OpensAt, ClosesAt,
    MaxPerParticipant, ISNULL(Used,0) AS Used, ISNULL(Approved,0) AS Approved, Points, Multiplier, State,
    LastSubmissionId, LastStatus
  FROM dbo.fn_GuestMissionState(@GuestId)
  ORDER BY CASE State WHEN 'Revision' THEN 0 WHEN 'Available' THEN 1 WHEN 'Pending' THEN 2 WHEN 'Auto' THEN 3 WHEN 'Locked' THEN 4 WHEN 'Done' THEN 5 ELSE 6 END,
    SortOrder, MissionId;
END
GO
/* משימה אחת + ההגשה האחרונה (לעריכה אחרי בקשת תיקון). 1) משימה 2) הגשה אחרונה */
CREATE OR ALTER PROC dbo.usp_GetMission @GuestId INT, @MissionId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT MissionId, Title, Description, Icon, ImageUrl, Kind, InputType, RequiresApproval, OpensAt, ClosesAt,
    MaxPerParticipant, ISNULL(Used,0) AS Used, ISNULL(Approved,0) AS Approved, Points, Multiplier, State, ConfigJson,
    LastSubmissionId, LastStatus, LastNote
  FROM dbo.fn_GuestMissionState(@GuestId) WHERE MissionId=@MissionId;
  SELECT TOP 1 SubmissionId, Attempt, Status, PayloadText, MediaKind, ReviewerNote, PointsAwarded, BonusPoints, CreatedAt, UpdatedAt
  FROM dbo.MissionSubmissions s
  WHERE s.GuestId=@GuestId AND s.MissionId=@MissionId AND EXISTS(SELECT 1 FROM dbo.fn_GuestMissions(@GuestId) m WHERE m.MissionId=@MissionId)
  ORDER BY SubmissionId DESC;
END
GO

/* ===== מוזמן: הגשה =====
   Status: OK | Disabled | Paused | NotFound | NotManual | NotOpen | Closed | HasOpen | LimitReached | Full | BadText | BadLink | BadChoice | BadMedia
   הגשה עם אותו @Key מחזירה את ההגשה הקיימת (Duplicate=1), בלי הגשה נוספת. */
CREATE OR ALTER PROC dbo.usp_SubmitMission
  @GuestId INT, @MissionId INT, @Key VARCHAR(100), @Text NVARCHAR(2000)=NULL,
  @MediaKind VARCHAR(10)=NULL, @MediaKey VARCHAR(64)=NULL, @MediaType VARCHAR(40)=NULL
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @sid INT, @bad VARCHAR(20);
  SET @Text=NULLIF(LTRIM(RTRIM(@Text)),N'');
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('MissionsEnabled')=0 BEGIN SELECT 'Disabled' AS Status; RETURN; END
  IF dbo.fn_PointsPaused()=1 BEGIN SELECT 'Paused' AS Status; RETURN; END

  BEGIN TRAN;
  -- נעילת המשימה: הגשות לאותה משימה בתור (MaxTotal, הגשה כפולה)
  DECLARE @kind VARCHAR(10), @input VARCHAR(20), @appr BIT, @opens DATETIME2, @closes DATETIME2, @maxPer INT, @maxTotal INT, @cfg NVARCHAR(MAX);
  SELECT @kind=Kind, @input=InputType, @appr=RequiresApproval, @opens=OpensAt, @closes=ClosesAt, @maxPer=MaxPerParticipant, @maxTotal=MaxTotal, @cfg=ConfigJson
  FROM dbo.Missions WITH (UPDLOCK,ROWLOCK) WHERE MissionId=@MissionId;

  SELECT @sid=SubmissionId FROM dbo.MissionSubmissions WHERE GuestId=@GuestId AND IdempotencyKey=@Key;
  IF @sid IS NOT NULL
  BEGIN
    COMMIT;
    SELECT 'OK' AS Status, CAST(1 AS BIT) AS Duplicate, SubmissionId, Status AS SubmissionStatus, ISNULL(PointsAwarded,0)+BonusPoints AS Awarded
    FROM dbo.MissionSubmissions WHERE SubmissionId=@sid;
    RETURN;
  END

  IF @kind IS NULL OR NOT EXISTS(SELECT 1 FROM dbo.fn_GuestMissions(@GuestId) WHERE MissionId=@MissionId)
    BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  IF @kind<>'Manual' BEGIN ROLLBACK; SELECT 'NotManual' AS Status; RETURN; END
  IF @opens > @now BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
  IF @closes <= @now BEGIN ROLLBACK; SELECT 'Closed' AS Status; RETURN; END
  IF EXISTS(SELECT 1 FROM dbo.MissionSubmissions WHERE GuestId=@GuestId AND MissionId=@MissionId AND Status IN ('PendingApproval','RequiresRevision'))
    BEGIN ROLLBACK; SELECT 'HasOpen' AS Status; RETURN; END
  IF (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE GuestId=@GuestId AND MissionId=@MissionId AND Status='Approved') >= @maxPer
    BEGIN ROLLBACK; SELECT 'LimitReached' AS Status; RETURN; END
  IF @maxTotal IS NOT NULL AND (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE MissionId=@MissionId AND Status IN ('PendingApproval','Approved','RequiresRevision')) >= @maxTotal
    BEGIN ROLLBACK; SELECT 'Full' AS Status; RETURN; END
  SET @bad=dbo.fn_MissionInputError(@input,@cfg,@Text,@MediaKind);
  IF @bad IS NOT NULL BEGIN ROLLBACK; SELECT @bad AS Status; RETURN; END

  INSERT dbo.MissionSubmissions(MissionId,GuestId,PayloadText,MediaKind,MediaKey,MediaType,IdempotencyKey)
  VALUES(@MissionId,@GuestId,CASE WHEN @input='SimpleConfirm' THEN NULL ELSE @Text END,@MediaKind,@MediaKey,@MediaType,@Key);
  SET @sid=SCOPE_IDENTITY();

  -- אישור פשוט או בחירה, בלי אישור מנהל: מאושר מיד (תוכן חופשי תמיד עובר מנהל, נאכף בשמירת המשימה)
  DECLARE @st VARCHAR(20), @amount INT=0, @g INT;
  IF @appr=0 AND @input IN ('SimpleConfirm','Choice')
    EXEC dbo.usp_SubmissionApproveCore @sid,NULL,0,'Private',NULL,1,@st OUTPUT,@amount OUTPUT,@g OUTPUT;
  COMMIT;

  SELECT 'OK' AS Status, CAST(0 AS BIT) AS Duplicate, SubmissionId, Status AS SubmissionStatus, @amount AS Awarded
  FROM dbo.MissionSubmissions WHERE SubmissionId=@sid;
END
GO
/* הגשה מחודשת אחרי "נדרש תיקון קטן". התוכן הקודם נשמר בהיסטוריה */
CREATE OR ALTER PROC dbo.usp_ResubmitMission
  @GuestId INT, @SubmissionId INT, @Text NVARCHAR(2000)=NULL,
  @MediaKind VARCHAR(10)=NULL, @MediaKey VARCHAR(64)=NULL, @MediaType VARCHAR(40)=NULL
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @bad VARCHAR(20);
  SET @Text=NULLIF(LTRIM(RTRIM(@Text)),N'');
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('MissionsEnabled')=0 BEGIN SELECT 'Disabled' AS Status; RETURN; END
  IF dbo.fn_PointsPaused()=1 BEGIN SELECT 'Paused' AS Status; RETURN; END
  BEGIN TRAN;
  DECLARE @st VARCHAR(20), @attempt INT, @input VARCHAR(20), @cfg NVARCHAR(MAX), @closes DATETIME2, @oldText NVARCHAR(2000), @oldMedia VARCHAR(64), @mid INT;
  SELECT @st=s.Status, @attempt=s.Attempt, @input=m.InputType, @cfg=m.ConfigJson, @closes=m.ClosesAt,
    @oldText=s.PayloadText, @oldMedia=s.MediaKey, @mid=s.MissionId
  FROM dbo.MissionSubmissions s WITH (UPDLOCK,ROWLOCK) JOIN dbo.Missions m ON m.MissionId=s.MissionId
  WHERE s.SubmissionId=@SubmissionId AND s.GuestId=@GuestId;
  IF @st IS NULL OR NOT EXISTS(SELECT 1 FROM dbo.fn_GuestMissions(@GuestId) WHERE MissionId=@mid) BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  IF @st<>'RequiresRevision' BEGIN ROLLBACK; SELECT 'NotRevision' AS Status; RETURN; END
  IF @closes <= @now BEGIN ROLLBACK; SELECT 'Closed' AS Status; RETURN; END
  -- בלי קובץ חדש: נשאר הקובץ הקודם
  IF @MediaKey IS NULL SELECT @MediaKind=MediaKind, @MediaKey=MediaKey, @MediaType=MediaType FROM dbo.MissionSubmissions WHERE SubmissionId=@SubmissionId;
  SET @bad=dbo.fn_MissionInputError(@input,@cfg,@Text,@MediaKind);
  IF @bad IS NOT NULL BEGIN ROLLBACK; SELECT @bad AS Status; RETURN; END

  INSERT dbo.MissionSubmissionReviews(SubmissionId,Attempt,Decision,Snapshot)
  VALUES(@SubmissionId,@attempt,'Resubmit',LEFT(COALESCE(@oldText,N'')+CASE WHEN @oldMedia IS NOT NULL THEN CONCAT(N' [',@oldMedia,N']') ELSE N'' END,2000));
  UPDATE dbo.MissionSubmissions
     SET Status='PendingApproval', Attempt=Attempt+1, PayloadText=CASE WHEN @input='SimpleConfirm' THEN NULL ELSE @Text END,
         MediaKind=@MediaKind, MediaKey=@MediaKey, MediaType=@MediaType, UpdatedAt=@now, LockedBy=NULL, LockedUntil=NULL
  WHERE SubmissionId=@SubmissionId;
  COMMIT;
  SELECT 'OK' AS Status, @SubmissionId AS SubmissionId, 'PendingApproval' AS SubmissionStatus;
END
GO
CREATE OR ALTER PROC dbo.usp_CancelSubmission @GuestId INT, @SubmissionId INT AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  BEGIN TRAN;
  DECLARE @st VARCHAR(20), @attempt INT;
  SELECT @st=Status, @attempt=Attempt FROM dbo.MissionSubmissions WITH (UPDLOCK,ROWLOCK) WHERE SubmissionId=@SubmissionId AND GuestId=@GuestId;
  IF @st IS NULL BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  IF @st NOT IN ('PendingApproval','RequiresRevision') BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
  UPDATE dbo.MissionSubmissions SET Status='Cancelled', LockedBy=NULL, LockedUntil=NULL, UpdatedAt=SYSUTCDATETIME() WHERE SubmissionId=@SubmissionId;
  INSERT dbo.MissionSubmissionReviews(SubmissionId,Attempt,Decision) VALUES(@SubmissionId,@attempt,'Cancel');
  COMMIT;
  SELECT 'OK' AS Status;
END
GO

/* ===== מוזמן: ארנק, היסטוריה, הגשות, התראות ===== */
CREATE OR ALTER PROC dbo.usp_GetMyWallet @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT ISNULL(w.Balance,0) AS Balance, ISNULL(w.Reserved,0) AS Reserved, ISNULL(w.TotalEarned,0) AS TotalEarned,
    ISNULL((SELECT SUM(dbo.fn_MissionPoints(m.Points,m.Multiplier)) FROM dbo.MissionSubmissions s JOIN dbo.Missions m ON m.MissionId=s.MissionId
            WHERE s.GuestId=@GuestId AND s.Status='PendingApproval'),0) AS PendingPoints,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE GuestId=@GuestId AND Status='Approved') AS Completed,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE GuestId=@GuestId AND Status='PendingApproval') AS PendingCount,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE GuestId=@GuestId AND Status='RequiresRevision') AS RevisionCount,
    (SELECT COUNT(*) FROM dbo.Notifications WHERE GuestId=@GuestId AND ReadAt IS NULL) AS Unread
  FROM (SELECT @GuestId AS GuestId) x LEFT JOIN dbo.PointWallets w ON w.GuestId=x.GuestId;
END
GO
CREATE OR ALTER PROC dbo.usp_GetMyTransactions @GuestId INT, @BeforeId INT=NULL, @Take INT=30 AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP (CASE WHEN @Take BETWEEN 1 AND 100 THEN @Take ELSE 30 END)
    TxnId, Type, Amount, BalanceAfter,
    -- סיבה של תיקון או ביטול היא פנימית (למנהלים). המוזמן רואה רק "תיקון" / "ביטול"
    CASE WHEN Type IN ('AdminAdjustment','Reversal') THEN NULL ELSE Description END AS Description, CreatedAt
  FROM dbo.PointTransactions
  WHERE GuestId=@GuestId AND (@BeforeId IS NULL OR TxnId<@BeforeId)
  ORDER BY TxnId DESC;
END
GO
CREATE OR ALTER PROC dbo.usp_GetMySubmissions @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP 100 s.SubmissionId, s.MissionId, m.Title, m.InputType, s.Status, s.ReviewerNote, s.Attempt,
    dbo.fn_MissionPoints(m.Points,m.Multiplier) AS Points, ISNULL(s.PointsAwarded,0)+s.BonusPoints AS Awarded,
    s.CreatedAt, s.UpdatedAt
  FROM dbo.MissionSubmissions s JOIN dbo.Missions m ON m.MissionId=s.MissionId
  WHERE s.GuestId=@GuestId AND s.Status<>'Cancelled'
  ORDER BY s.UpdatedAt DESC;
END
GO
/* קובץ של הגשה: לבעלים (@GuestId) או למנהל (@GuestId NULL) */
CREATE OR ALTER PROC dbo.usp_GetSubmissionMedia @SubmissionId INT, @GuestId INT=NULL AS
BEGIN
  SET NOCOUNT ON;
  SELECT MediaKind, MediaKey, MediaType FROM dbo.MissionSubmissions
  WHERE SubmissionId=@SubmissionId AND MediaKey IS NOT NULL AND (@GuestId IS NULL OR GuestId=@GuestId);
END
GO
CREATE OR ALTER PROC dbo.usp_GetNotifications @GuestId INT, @Take INT=30 AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP (CASE WHEN @Take BETWEEN 1 AND 100 THEN @Take ELSE 30 END)
    NotificationId, Type, Title, Body, Link, ReadAt, CreatedAt
  FROM dbo.Notifications WHERE GuestId=@GuestId ORDER BY NotificationId DESC;
  SELECT COUNT(*) AS Unread FROM dbo.Notifications WHERE GuestId=@GuestId AND ReadAt IS NULL;
END
GO
CREATE OR ALTER PROC dbo.usp_MarkNotificationsRead @GuestId INT, @UpToId INT=NULL AS
BEGIN
  SET NOCOUNT ON;
  UPDATE dbo.Notifications SET ReadAt=SYSUTCDATETIME()
  WHERE GuestId=@GuestId AND ReadAt IS NULL AND (@UpToId IS NULL OR NotificationId<=@UpToId);
  SELECT 'OK' AS Status, @@ROWCOUNT AS Marked;
END
GO

/* ===== משימות אוטומטיות (המשחק). בלי לשנות את פרוצדורות המשחק ===== */
/* משימה אוטומטית אחת למוזמן אחד, בטרנזקציה משלה. @Status: OK | Duplicate | NotEligible | Disabled */
CREATE OR ALTER PROC dbo.usp_PointsGrantAutoOne @GuestId INT, @MissionId INT, @Amount INT OUTPUT, @Status VARCHAR(20) OUTPUT AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @Amount=0;
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('MissionsEnabled')=0 BEGIN SET @Status='Disabled'; RETURN; END
  DECLARE @pts INT, @title NVARCHAR(120), @event VARCHAR(30), @now DATETIME2=SYSUTCDATETIME(), @txn INT;
  SELECT @pts=dbo.fn_MissionPoints(Points,Multiplier), @title=Title, @event=AutoEvent
  FROM dbo.fn_GuestMissions(@GuestId)
  WHERE MissionId=@MissionId AND Kind='Auto' AND (OpensAt IS NULL OR OpensAt<=@now) AND (ClosesAt IS NULL OR ClosesAt>@now);
  IF @pts IS NULL OR @pts<=0 BEGIN SET @Status='NotEligible'; RETURN; END
  DECLARE @k VARCHAR(100)=CONCAT('auto:',@MissionId,':',@GuestId);
  DECLARE @type VARCHAR(30)=CASE WHEN @event LIKE 'Game%' THEN 'GameReward' ELSE 'MissionReward' END;
  BEGIN TRAN;
  EXEC dbo.usp_PointsPost @GuestId,@type,@pts,'AutoMission',@MissionId,@k,1,@title,NULL,NULL,@txn OUTPUT,@Status OUTPUT;
  IF @Status='OK'
  BEGIN
    SET @Amount=@pts;
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    VALUES(@GuestId,'PointsReceived',CONCAT(N'קיבלת ',@pts,N' נקודות'),@title,N'/me');
  END
  COMMIT;
END
GO
/* אירוע מהמשחק (GameStarted / GameFinished): מעניק את כל המשימות האוטומטיות שמתאימות */
CREATE OR ALTER PROC dbo.usp_PointsGrantAuto @Event VARCHAR(30), @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @r TABLE(GuestId INT, MissionId INT, Amount INT);
  DECLARE @mid INT, @amount INT, @st VARCHAR(20);
  DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT MissionId FROM dbo.fn_GuestMissions(@GuestId) m
    WHERE Kind='Auto' AND AutoEvent=@Event
      AND NOT EXISTS(SELECT 1 FROM dbo.PointTransactions p WHERE p.GuestId=@GuestId AND p.SourceType='AutoMission' AND p.SourceId=m.MissionId);
  OPEN c; FETCH NEXT FROM c INTO @mid;
  WHILE @@FETCH_STATUS=0
  BEGIN
    EXEC dbo.usp_PointsGrantAutoOne @GuestId,@mid,@amount OUTPUT,@st OUTPUT;
    IF @st='OK' INSERT @r VALUES(@GuestId,@mid,@amount);
    FETCH NEXT FROM c INTO @mid;
  END
  CLOSE c; DEALLOCATE c;
  SELECT GuestId, MissionId, Amount FROM @r;
END
GO
/* רשת ביטחון (כל דקה מהשרת): מי שהתחיל/סיים משחק ולא קיבל. כולל טלפון כשר */
CREATE OR ALTER PROC dbo.usp_PointsSyncAuto AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @r TABLE(GuestId INT, MissionId INT, Amount INT);
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('MissionsEnabled')=0 BEGIN SELECT GuestId, MissionId, Amount FROM @r; RETURN; END
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @g INT, @mid INT, @amount INT, @st VARCHAR(20);
  DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT TOP 500 a.GuestId, m.MissionId
    FROM dbo.Attempts a
    JOIN dbo.Missions m ON m.Kind='Auto' AND m.IsActive=1
      AND (m.OpensAt IS NULL OR m.OpensAt<=@now) AND (m.ClosesAt IS NULL OR m.ClosesAt>@now)
      AND (m.AutoEvent='GameStarted' OR (m.AutoEvent='GameFinished' AND a.FinishedAt IS NOT NULL))
    WHERE NOT EXISTS(SELECT 1 FROM dbo.PointTransactions p WHERE p.GuestId=a.GuestId AND p.SourceType='AutoMission' AND p.SourceId=m.MissionId)
      AND EXISTS(SELECT 1 FROM dbo.fn_GuestMissions(a.GuestId) v WHERE v.MissionId=m.MissionId);
  OPEN c; FETCH NEXT FROM c INTO @g, @mid;
  WHILE @@FETCH_STATUS=0
  BEGIN
    EXEC dbo.usp_PointsGrantAutoOne @g,@mid,@amount OUTPUT,@st OUTPUT;
    IF @st='OK' INSERT @r VALUES(@g,@mid,@amount);
    FETCH NEXT FROM c INTO @g, @mid;
  END
  CLOSE c; DEALLOCATE c;
  SELECT GuestId, MissionId, Amount FROM @r;
END
GO

/* ===== מנהל: משימות ===== */
CREATE OR ALTER PROC dbo.usp_AdminListMissions AS
BEGIN
  SET NOCOUNT ON;
  SELECT m.MissionId, m.Title, m.Description, m.Icon, m.ImageUrl, m.Points, m.Kind, m.InputType, m.RequiresApproval, m.AutoEvent,
    m.OpensAt, m.ClosesAt, m.MaxPerParticipant, m.MaxTotal, m.Multiplier, m.SortOrder, m.IsActive, m.IsSecret, m.ConfigJson,
    m.CreatedAt, m.UpdatedAt,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions s WHERE s.MissionId=m.MissionId AND s.Status='PendingApproval') AS Pending,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions s WHERE s.MissionId=m.MissionId AND s.Status='Approved') AS Approved,
    (SELECT COUNT(*) FROM dbo.PointTransactions p WHERE p.SourceType='AutoMission' AND p.SourceId=m.MissionId) AS AutoGranted,
    (SELECT a.GuestId, a.FamilyId FROM dbo.MissionAssignments a WHERE a.MissionId=m.MissionId FOR JSON PATH) AS AssignmentsJson
  FROM dbo.Missions m ORDER BY m.SortOrder, m.MissionId;
END
GO
/* @Json: {"missionId":null|n,"title":"...","description":"...","icon":"...","imageUrl":null,"points":50,"kind":"Manual",
   "inputType":"LongText","requiresApproval":true,"autoEvent":null,"opensAt":"ISO"|null,"closesAt":null,"maxPerParticipant":1,
   "maxTotal":null,"multiplier":1,"sortOrder":0,"isActive":false,"isSecret":false,"config":{...},"guestIds":[],"familyIds":[]}
   Status: OK | BadValue (Field) | NotFound */
CREATE OR ALTER PROC dbo.usp_AdminSaveMission @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, 'json' AS Field, CAST(NULL AS INT) AS MissionId; RETURN; END
  DECLARE @id INT, @title NVARCHAR(200), @desc NVARCHAR(MAX), @icon VARCHAR(30), @img NVARCHAR(300), @pts INT, @kind VARCHAR(10),
    @input VARCHAR(20), @appr BIT, @event VARCHAR(30), @opensS NVARCHAR(40), @closesS NVARCHAR(40), @maxPer INT, @maxTotal INT,
    @mult DECIMAL(6,2), @sort INT, @active BIT, @secret BIT, @cfg NVARCHAR(MAX);
  SELECT @id=missionId, @title=NULLIF(LTRIM(RTRIM(title)),N''), @desc=NULLIF(LTRIM(RTRIM(description)),N''), @icon=NULLIF(icon,''),
    @img=NULLIF(imageUrl,N''), @pts=points, @kind=ISNULL(kind,'Manual'), @input=ISNULL(inputType,'ShortText'), @appr=ISNULL(requiresApproval,1),
    @event=NULLIF(autoEvent,''), @opensS=opensAt, @closesS=closesAt, @maxPer=ISNULL(maxPerParticipant,1), @maxTotal=maxTotal,
    @mult=ISNULL(multiplier,1), @sort=ISNULL(sortOrder,0), @active=ISNULL(isActive,0), @secret=ISNULL(isSecret,0)
  FROM OPENJSON(@Json) WITH(missionId INT, title NVARCHAR(200), description NVARCHAR(MAX), icon VARCHAR(30), imageUrl NVARCHAR(300),
    points INT, kind VARCHAR(10), inputType VARCHAR(20), requiresApproval BIT, autoEvent VARCHAR(30), opensAt NVARCHAR(40), closesAt NVARCHAR(40),
    maxPerParticipant INT, maxTotal INT, multiplier DECIMAL(6,2), sortOrder INT, isActive BIT, isSecret BIT);
  SET @cfg=JSON_QUERY(@Json,'$.config');
  DECLARE @opens DATETIME2=dbo.fn_UtcFromIso(@opensS), @closes DATETIME2=dbo.fn_UtcFromIso(@closesS);
  DECLARE @bad VARCHAR(30)=CASE
    WHEN @title IS NULL OR LEN(@title)>120 THEN 'title'
    WHEN LEN(ISNULL(@desc,N''))>1000 THEN 'description'
    WHEN @pts IS NULL OR @pts<0 OR @pts>100000 THEN 'points'
    WHEN @kind NOT IN ('Manual','Auto') THEN 'kind'
    WHEN @kind='Manual' AND @input NOT IN ('ShortText','LongText','Image','Audio','SongLink','Choice','SimpleConfirm') THEN 'inputType'
    WHEN @kind='Auto' AND ISNULL(@event,'') NOT IN ('GameStarted','GameFinished') THEN 'autoEvent'
    WHEN @opensS IS NOT NULL AND @opensS<>N'' AND @opens IS NULL THEN 'opensAt'
    WHEN @closesS IS NOT NULL AND @closesS<>N'' AND @closes IS NULL THEN 'closesAt'
    WHEN @opens IS NOT NULL AND @closes IS NOT NULL AND @closes<=@opens THEN 'closesAt'
    WHEN @maxPer<1 OR @maxPer>100 THEN 'maxPerParticipant'
    WHEN @maxTotal IS NOT NULL AND @maxTotal<1 THEN 'maxTotal'
    WHEN @mult<=0 OR @mult>10 THEN 'multiplier'
    WHEN @kind='Manual' AND @input='Choice' AND (SELECT COUNT(*) FROM OPENJSON(@cfg,'$.choices') WHERE LEN(LTRIM(RTRIM([value])))>0)<2 THEN 'choices'
    WHEN TRY_CONVERT(INT,JSON_VALUE(@cfg,'$.maxLength')) NOT BETWEEN 1 AND 2000 THEN 'maxLength'
    WHEN @img IS NOT NULL AND @img NOT LIKE N'/media/%' THEN 'imageUrl'
    -- קהל יעד: מזהה שלא קיים היה הופך את המשימה לפתוחה לכולם. לכן דוחים
    WHEN EXISTS(SELECT 1 FROM OPENJSON(@Json,'$.guestIds') j WHERE NOT EXISTS(SELECT 1 FROM dbo.Guests g WHERE g.GuestId=TRY_CONVERT(INT,j.[value]))) THEN 'guestIds'
    WHEN EXISTS(SELECT 1 FROM OPENJSON(@Json,'$.familyIds') j WHERE NOT EXISTS(SELECT 1 FROM dbo.Families f WHERE f.FamilyId=TRY_CONVERT(INT,j.[value]))) THEN 'familyIds'
    ELSE NULL END;
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field, @id AS MissionId; RETURN; END

  -- משימה אוטומטית: בלי קלט ובלי אישור. תוכן חופשי: תמיד אישור מנהל (אי אפשר לכבות)
  IF @kind='Auto' SELECT @input='AutoDetected', @appr=0, @maxPer=1;
  ELSE SET @event=NULL;
  IF @input IN ('ShortText','LongText','Image','Audio','SongLink') SET @appr=1;

  BEGIN TRAN;
  IF @id IS NULL
  BEGIN
    INSERT dbo.Missions(Title,Description,Icon,ImageUrl,Points,Kind,InputType,RequiresApproval,AutoEvent,OpensAt,ClosesAt,
      MaxPerParticipant,MaxTotal,Multiplier,SortOrder,IsActive,IsSecret,ConfigJson)
    VALUES(@title,@desc,@icon,@img,@pts,@kind,@input,@appr,@event,@opens,@closes,@maxPer,@maxTotal,@mult,@sort,@active,@secret,@cfg);
    SET @id=SCOPE_IDENTITY();
  END
  ELSE
  BEGIN
    UPDATE dbo.Missions SET Title=@title, Description=@desc, Icon=@icon, ImageUrl=@img, Points=@pts, Kind=@kind, InputType=@input,
      RequiresApproval=@appr, AutoEvent=@event, OpensAt=@opens, ClosesAt=@closes, MaxPerParticipant=@maxPer, MaxTotal=@maxTotal,
      Multiplier=@mult, SortOrder=@sort, IsActive=@active, IsSecret=@secret, ConfigJson=@cfg, UpdatedAt=SYSUTCDATETIME()
    WHERE MissionId=@id;
    IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotFound' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS MissionId; RETURN; END
    DELETE dbo.MissionAssignments WHERE MissionId=@id;
  END
  INSERT dbo.MissionAssignments(MissionId,GuestId)
    SELECT DISTINCT @id, g.GuestId FROM OPENJSON(@Json,'$.guestIds') j JOIN dbo.Guests g ON g.GuestId=TRY_CONVERT(INT,j.[value]);
  INSERT dbo.MissionAssignments(MissionId,FamilyId)
    SELECT DISTINCT @id, f.FamilyId FROM OPENJSON(@Json,'$.familyIds') j JOIN dbo.Families f ON f.FamilyId=TRY_CONVERT(INT,j.[value]);
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SaveMission',CONCAT(N'MissionId=',@id),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS MissionId;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminDuplicateMission @MissionId INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF NOT EXISTS(SELECT 1 FROM dbo.Missions WHERE MissionId=@MissionId) BEGIN SELECT 'NotFound' AS Status, CAST(NULL AS INT) AS MissionId; RETURN; END
  BEGIN TRAN;
  INSERT dbo.Missions(Title,Description,Icon,ImageUrl,Points,Kind,InputType,RequiresApproval,AutoEvent,OpensAt,ClosesAt,
    MaxPerParticipant,MaxTotal,Multiplier,SortOrder,IsActive,IsSecret,ConfigJson)
  SELECT LEFT(Title+N' (עותק)',120),Description,Icon,ImageUrl,Points,Kind,InputType,RequiresApproval,AutoEvent,OpensAt,ClosesAt,
    MaxPerParticipant,MaxTotal,Multiplier,SortOrder+1,0,IsSecret,ConfigJson FROM dbo.Missions WHERE MissionId=@MissionId;
  DECLARE @id INT=SCOPE_IDENTITY();
  INSERT dbo.MissionAssignments(MissionId,GuestId,FamilyId) SELECT @id,GuestId,FamilyId FROM dbo.MissionAssignments WHERE MissionId=@MissionId;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('DuplicateMission',CONCAT(N'From=',@MissionId,N' New=',@id),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, @id AS MissionId;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminSetMissionActive @MissionId INT, @Active BIT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON;
  UPDATE dbo.Missions SET IsActive=@Active, UpdatedAt=SYSUTCDATETIME() WHERE MissionId=@MissionId;
  IF @@ROWCOUNT=0 BEGIN SELECT 'NotFound' AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES(CASE WHEN @Active=1 THEN 'ActivateMission' ELSE 'PauseMission' END,CONCAT(N'MissionId=',@MissionId),@Admin);
  SELECT 'OK' AS Status;
END
GO
/* מחיקה רק אם אין הגשות ואין נקודות. אחרת: Used (להשהות במקום) */
CREATE OR ALTER PROC dbo.usp_AdminDeleteMission @MissionId INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF EXISTS(SELECT 1 FROM dbo.MissionSubmissions WHERE MissionId=@MissionId)
     OR EXISTS(SELECT 1 FROM dbo.PointTransactions WHERE SourceType='AutoMission' AND SourceId=@MissionId)
  BEGIN SELECT 'Used' AS Status; RETURN; END
  BEGIN TRAN;
  DELETE dbo.Missions WHERE MissionId=@MissionId;
  IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('DeleteMission',CONCAT(N'MissionId=',@MissionId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status;
END
GO

/* ===== מנהל: מרכז אישורים ===== */
/* 1) הגשות לפי סינון (חדשות ראשונות) 2) ספירה לפי סטטוס */
CREATE OR ALTER PROC dbo.usp_AdminSubmissionQueue
  @Status VARCHAR(20)=NULL, @MissionId INT=NULL, @GuestId INT=NULL, @InputType VARCHAR(20)=NULL, @Skip INT=0, @Take INT=50
AS
BEGIN
  SET NOCOUNT ON;
  SELECT s.SubmissionId, s.MissionId, m.Title AS MissionTitle, m.InputType, dbo.fn_MissionPoints(m.Points,m.Multiplier) AS Points,
    s.GuestId, g.FullName AS GuestName, f.Name AS FamilyName, g.IsTest, s.Attempt, s.Status, s.PayloadText, s.MediaKind, s.MediaType,
    s.ReviewerNote, s.PointsAwarded, s.BonusPoints, s.Visibility, s.PublishedAt, s.ReviewedBy, s.ReviewedAt,
    CASE WHEN s.LockedUntil > SYSUTCDATETIME() THEN s.LockedBy END AS LockedBy,
    CASE WHEN s.LockedUntil > SYSUTCDATETIME() THEN s.LockedUntil END AS LockedUntil,
    CONVERT(VARCHAR(20), CAST(s.RowVersion AS BIGINT)) AS RowVersion, s.CreatedAt, s.UpdatedAt
  FROM dbo.MissionSubmissions s
  JOIN dbo.Missions m ON m.MissionId=s.MissionId
  JOIN dbo.Guests g ON g.GuestId=s.GuestId
  JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  WHERE (@Status IS NULL OR s.Status=@Status) AND (@MissionId IS NULL OR s.MissionId=@MissionId)
    AND (@GuestId IS NULL OR s.GuestId=@GuestId) AND (@InputType IS NULL OR m.InputType=@InputType)
  ORDER BY s.UpdatedAt DESC, s.SubmissionId DESC
  OFFSET (CASE WHEN @Skip>0 THEN @Skip ELSE 0 END) ROWS FETCH NEXT (CASE WHEN @Take BETWEEN 1 AND 200 THEN @Take ELSE 50 END) ROWS ONLY;
  SELECT Status, COUNT(*) AS Count FROM dbo.MissionSubmissions GROUP BY Status;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminSubmissionHistory @SubmissionId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT ReviewId, Attempt, Decision, Note, AdminName, Snapshot, CreatedAt
  FROM dbo.MissionSubmissionReviews WHERE SubmissionId=@SubmissionId ORDER BY ReviewId;
END
GO
/* נעילה למנהל שפתח את הפריט (AdminLockMinutes). @Release=1 משחרר. Status: OK | NotPending | LockedByOther | NotFound */
CREATE OR ALTER PROC dbo.usp_AdminSubmissionLock @SubmissionId INT, @Admin NVARCHAR(50), @Release BIT=0 AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @min INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('AdminLockMinutes')),5);
  -- הנעילה עצמה משנה את RowVersion, לכן מחזירים את החדש (הלקוח שולח אותו בהחלטה)
  DECLARE @rv TABLE(v BIGINT);
  IF @Release=1
  BEGIN
    UPDATE dbo.MissionSubmissions SET LockedBy=NULL, LockedUntil=NULL WHERE SubmissionId=@SubmissionId AND LockedBy=@Admin;
    SELECT 'OK' AS Status, CAST(NULL AS NVARCHAR(50)) AS LockedBy, CAST(NULL AS DATETIME2) AS LockedUntil, CAST(NULL AS VARCHAR(20)) AS RowVersion; RETURN;
  END
  UPDATE dbo.MissionSubmissions SET LockedBy=@Admin, LockedUntil=DATEADD(MINUTE,@min,@now)
  OUTPUT CAST(inserted.RowVersion AS BIGINT) INTO @rv
  WHERE SubmissionId=@SubmissionId AND Status='PendingApproval' AND (LockedBy IS NULL OR LockedUntil<@now OR LockedBy=@Admin);
  IF @@ROWCOUNT=1 BEGIN SELECT 'OK' AS Status, @Admin AS LockedBy, DATEADD(MINUTE,@min,@now) AS LockedUntil,
    (SELECT CONVERT(VARCHAR(20),v) FROM @rv) AS RowVersion; RETURN; END
  IF NOT EXISTS(SELECT 1 FROM dbo.MissionSubmissions WHERE SubmissionId=@SubmissionId)
    BEGIN SELECT 'NotFound' AS Status, CAST(NULL AS NVARCHAR(50)) AS LockedBy, CAST(NULL AS DATETIME2) AS LockedUntil, CAST(NULL AS VARCHAR(20)) AS RowVersion; RETURN; END
  SELECT CASE WHEN Status<>'PendingApproval' THEN 'NotPending' ELSE 'LockedByOther' END AS Status, LockedBy, LockedUntil,
    CONVERT(VARCHAR(20),CAST(RowVersion AS BIGINT)) AS RowVersion
  FROM dbo.MissionSubmissions WHERE SubmissionId=@SubmissionId;
END
GO
/* החלטה: Approve | Revise | Reject.
   Status: OK | NotFound | NotPending | LockedByOther | Conflict | NoteRequired | BadDecision */
CREATE OR ALTER PROC dbo.usp_AdminSubmissionDecide
  @SubmissionId INT, @Decision VARCHAR(10), @Admin NVARCHAR(50), @Note NVARCHAR(500)=NULL, @Bonus INT=0,
  @Visibility VARCHAR(10)='Private', @RowVersion BIGINT=NULL
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @Note=NULLIF(LTRIM(RTRIM(@Note)),N'');
  IF @Decision NOT IN ('Approve','Revise','Reject') BEGIN SELECT 'BadDecision' AS Status; RETURN; END
  IF ISNULL(@Visibility,'Private') NOT IN ('Private','Family','Screen','Album') SET @Visibility='Private';
  IF @Decision='Revise' AND @Note IS NULL BEGIN SELECT 'NoteRequired' AS Status; RETURN; END
  IF @Bonus<0 OR @Bonus>100000 SET @Bonus=0;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @st VARCHAR(20), @lockBy NVARCHAR(50), @lockUntil DATETIME2, @rv BIGINT,
    @g INT, @attempt INT, @mid INT, @title NVARCHAR(120), @amount INT=0, @cs VARCHAR(20);
  BEGIN TRAN;
  SELECT @st=s.Status, @lockBy=s.LockedBy, @lockUntil=s.LockedUntil, @rv=CAST(s.RowVersion AS BIGINT), @g=s.GuestId, @attempt=s.Attempt,
    @mid=s.MissionId, @title=m.Title
  FROM dbo.MissionSubmissions s WITH (UPDLOCK,ROWLOCK) JOIN dbo.Missions m ON m.MissionId=s.MissionId WHERE s.SubmissionId=@SubmissionId;
  IF @st IS NULL BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  IF @st<>'PendingApproval' BEGIN ROLLBACK; SELECT 'NotPending' AS Status, @st AS SubmissionStatus; RETURN; END
  IF @lockBy IS NOT NULL AND @lockBy<>@Admin AND @lockUntil>@now BEGIN ROLLBACK; SELECT 'LockedByOther' AS Status, @lockBy AS LockedBy; RETURN; END
  IF @RowVersion IS NOT NULL AND @RowVersion<>@rv BEGIN ROLLBACK; SELECT 'Conflict' AS Status; RETURN; END

  IF @Decision='Approve'
    EXEC dbo.usp_SubmissionApproveCore @SubmissionId,@Admin,@Bonus,@Visibility,@Note,0,@cs OUTPUT,@amount OUTPUT,@g OUTPUT;
  ELSE
  BEGIN
    UPDATE dbo.MissionSubmissions
       SET Status=CASE WHEN @Decision='Revise' THEN 'RequiresRevision' ELSE 'Rejected' END, ReviewerNote=@Note,
           ReviewedBy=@Admin, ReviewedAt=@now, LockedBy=NULL, LockedUntil=NULL, UpdatedAt=@now
    WHERE SubmissionId=@SubmissionId;
    INSERT dbo.MissionSubmissionReviews(SubmissionId,Attempt,Decision,Note,AdminName) VALUES(@SubmissionId,@attempt,@Decision,@Note,@Admin);
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    VALUES(@g,
      CASE WHEN @Decision='Revise' THEN 'SubmissionRevision' ELSE 'SubmissionRejected' END,
      CASE WHEN @Decision='Revise' THEN N'נדרש תיקון קטן' ELSE N'הפעם לא נוכל לצרף' END,
      COALESCE(@Note, CONCAT(N'על "',@title,N'". תודה שניסית!')),
      CONCAT(N'/missions/',@mid));
  END
  INSERT dbo.AdminAudit(Action,Details,Actor)
  VALUES(CONCAT(@Decision,'Submission'),CONCAT(N'SubmissionId=',@SubmissionId,CASE WHEN @Bonus>0 THEN CONCAT(N' Bonus=',@Bonus) ELSE N'' END),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, @g AS GuestId, @amount AS Amount,
    CASE @Decision WHEN 'Approve' THEN 'Approved' WHEN 'Revise' THEN 'RequiresRevision' ELSE 'Rejected' END AS SubmissionStatus;
END
GO
/* אישור מרוכז (@Json = [1,2,3]). כל פריט בטרנזקציה משלו; פריט נעול למנהל אחר או שכבר טופל מדולג */
CREATE OR ALTER PROC dbo.usp_AdminSubmissionsApproveBulk @Json NVARCHAR(MAX), @Admin NVARCHAR(50), @Visibility VARCHAR(10)='Private' AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @r TABLE(SubmissionId INT, Status VARCHAR(20), GuestId INT, Amount INT);
  IF ISJSON(@Json)<>1 BEGIN SELECT SubmissionId, Status, GuestId, Amount FROM @r; RETURN; END
  IF ISNULL(@Visibility,'Private') NOT IN ('Private','Family','Screen','Album') SET @Visibility='Private';
  DECLARE @sid INT, @cs VARCHAR(20), @amount INT, @g INT, @lockBy NVARCHAR(50), @lockUntil DATETIME2;
  DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT DISTINCT TOP 200 TRY_CONVERT(INT,[value]) FROM OPENJSON(@Json) WHERE TRY_CONVERT(INT,[value]) IS NOT NULL;
  OPEN c; FETCH NEXT FROM c INTO @sid;
  WHILE @@FETCH_STATUS=0
  BEGIN
    BEGIN TRAN;
    SELECT @lockBy=NULL, @lockUntil=NULL;
    SELECT @lockBy=LockedBy, @lockUntil=LockedUntil FROM dbo.MissionSubmissions WITH (UPDLOCK,ROWLOCK) WHERE SubmissionId=@sid;
    IF @lockBy IS NOT NULL AND @lockBy<>@Admin AND @lockUntil>SYSUTCDATETIME()
    BEGIN
      ROLLBACK; INSERT @r VALUES(@sid,'LockedByOther',NULL,0);
    END
    ELSE
    BEGIN
      EXEC dbo.usp_SubmissionApproveCore @sid,@Admin,0,@Visibility,NULL,0,@cs OUTPUT,@amount OUTPUT,@g OUTPUT;
      IF @cs='OK' INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('ApproveSubmission',CONCAT(N'SubmissionId=',@sid,N' Bulk'),@Admin);
      COMMIT;
      INSERT @r VALUES(@sid,@cs,@g,@amount);
    END
    FETCH NEXT FROM c INTO @sid;
  END
  CLOSE c; DEALLOCATE c;
  SELECT SubmissionId, Status, GuestId, Amount FROM @r;
END
GO
/* פרסום הגשה שאושרה: Private (הסרה) | Family | Screen | Album. @PublishAt NULL = עכשיו */
CREATE OR ALTER PROC dbo.usp_AdminSubmissionPublish @SubmissionId INT, @Visibility VARCHAR(10), @PublishAt NVARCHAR(40)=NULL, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF @Visibility NOT IN ('Private','Family','Screen','Album') BEGIN SELECT 'BadValue' AS Status; RETURN; END
  BEGIN TRAN;
  DECLARE @st VARCHAR(20)=(SELECT Status FROM dbo.MissionSubmissions WITH (UPDLOCK,ROWLOCK) WHERE SubmissionId=@SubmissionId);
  IF @st IS NULL BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  IF @st<>'Approved' BEGIN ROLLBACK; SELECT 'NotApproved' AS Status; RETURN; END
  DECLARE @at DATETIME2=dbo.fn_UtcFromIso(@PublishAt);
  EXEC dbo.usp_SubmissionSetVisibilityCore @SubmissionId,@Visibility,@at,@Admin;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('PublishSubmission',CONCAT(N'SubmissionId=',@SubmissionId,N' ',@Visibility),@Admin);
  COMMIT;
  SELECT 'OK' AS Status;
END
GO

/* ===== מנהל: נקודות ===== */
/* @Kind: Bonus (נספר ביעד, רק חיובי, המוזמן מקבל התראה) | Adjust (תיקון, לא נספר ביעד, חיובי או שלילי). סיבה חובה.
   Status: OK | Duplicate | Insufficient | BadValue | ReasonRequired | NotFound */
CREATE OR ALTER PROC dbo.usp_AdminPointsGrant
  @GuestId INT, @Kind VARCHAR(10), @Amount INT, @Reason NVARCHAR(300), @Admin NVARCHAR(50), @Key VARCHAR(100)
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @Reason=NULLIF(LTRIM(RTRIM(@Reason)),N'');
  IF @Reason IS NULL BEGIN SELECT 'ReasonRequired' AS Status; RETURN; END
  IF @Kind NOT IN ('Bonus','Adjust') OR @Amount IS NULL OR @Amount=0 OR ABS(@Amount)>100000 OR (@Kind='Bonus' AND @Amount<0)
    BEGIN SELECT 'BadValue' AS Status; RETURN; END
  IF NOT EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@GuestId) BEGIN SELECT 'NotFound' AS Status; RETURN; END
  DECLARE @txn INT, @st VARCHAR(20), @type VARCHAR(30)=CASE WHEN @Kind='Bonus' THEN 'AdminBonus' ELSE 'AdminAdjustment' END,
    @counts BIT=CASE WHEN @Kind='Bonus' THEN 1 ELSE 0 END;
  BEGIN TRAN;
  EXEC dbo.usp_PointsPost @GuestId,@type,@Amount,'Admin',NULL,@Key,@counts,@Reason,@Admin,NULL,@txn OUTPUT,@st OUTPUT;
  IF @st<>'OK' BEGIN ROLLBACK; SELECT @st AS Status; RETURN; END
  IF @Kind='Bonus'
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link) VALUES(@GuestId,'PointsReceived',CONCAT(N'קיבלת ',@Amount,N' נקודות'),@Reason,N'/me');
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES(CASE WHEN @Kind='Bonus' THEN 'PointsBonus' ELSE 'PointsAdjust' END,
    LEFT(CONCAT(N'GuestId=',@GuestId,N' Amount=',@Amount,N' TxnId=',@txn),400),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, @txn AS TxnId, @GuestId AS GuestId;
END
GO
/* ביטול תנועה בתנועה נגדית (אין מחיקה). Status: OK | NotFound | AlreadyReversed | NotReversible | Insufficient | ReasonRequired */
CREATE OR ALTER PROC dbo.usp_AdminPointsReverse @TxnId INT, @Reason NVARCHAR(300), @Admin NVARCHAR(50) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @Reason=NULLIF(LTRIM(RTRIM(@Reason)),N'');
  IF @Reason IS NULL BEGIN SELECT 'ReasonRequired' AS Status; RETURN; END
  DECLARE @g INT, @amount INT, @type VARCHAR(30), @counts BIT, @txn INT, @st VARCHAR(20);
  SELECT @g=GuestId, @amount=Amount, @type=Type, @counts=CountsTowardGoal FROM dbo.PointTransactions WHERE TxnId=@TxnId;
  IF @g IS NULL BEGIN SELECT 'NotFound' AS Status; RETURN; END
  IF @type IN ('Reversal','GiftSent','GiftReceived') BEGIN SELECT 'NotReversible' AS Status; RETURN; END
  IF EXISTS(SELECT 1 FROM dbo.PointTransactions WHERE ReversalOfId=@TxnId) BEGIN SELECT 'AlreadyReversed' AS Status; RETURN; END
  DECLARE @k VARCHAR(100)=CONCAT('reverse:',@TxnId), @d NVARCHAR(300)=LEFT(CONCAT(N'ביטול: ',@Reason),300), @neg INT=-@amount;
  BEGIN TRAN;
  EXEC dbo.usp_PointsPost @g,'Reversal',@neg,'Txn',@TxnId,@k,@counts,@d,@Admin,@TxnId,@txn OUTPUT,@st OUTPUT;
  IF @st='Duplicate' BEGIN ROLLBACK; SELECT 'AlreadyReversed' AS Status; RETURN; END
  IF @st<>'OK' BEGIN ROLLBACK; SELECT @st AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('PointsReverse',CONCAT(N'TxnId=',@TxnId,N' New=',@txn),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, @txn AS TxnId, @g AS GuestId;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminWallets AS
BEGIN
  SET NOCOUNT ON;
  SELECT g.GuestId, g.FullName, f.Name AS FamilyName, g.FamilyId, g.IsTest, g.IsActive,
    ISNULL(w.Balance,0) AS Balance, ISNULL(w.Reserved,0) AS Reserved, ISNULL(w.TotalEarned,0) AS TotalEarned,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions s WHERE s.GuestId=g.GuestId AND s.Status='PendingApproval') AS Pending,
    w.UpdatedAt AS LastActivity
  FROM dbo.Guests g JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  LEFT JOIN dbo.PointWallets w ON w.GuestId=g.GuestId
  ORDER BY f.SortOrder, f.Name, g.FullName;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminGuestTransactions @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP 300 t.TxnId, t.Type, t.Amount, t.BalanceAfter, t.SourceType, t.SourceId, t.CountsTowardGoal, t.Description, t.AdminName,
    t.ReversalOfId, CAST(CASE WHEN EXISTS(SELECT 1 FROM dbo.PointTransactions r WHERE r.ReversalOfId=t.TxnId) THEN 1 ELSE 0 END AS BIT) AS Reversed,
    t.CreatedAt
  FROM dbo.PointTransactions t WHERE t.GuestId=@GuestId ORDER BY t.TxnId DESC;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminSetTestGuest @GuestId INT, @IsTest BIT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON;
  UPDATE dbo.Guests SET IsTest=@IsTest WHERE GuestId=@GuestId;
  IF @@ROWCOUNT=0 BEGIN SELECT 'NotFound' AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SetTestGuest',CONCAT(N'GuestId=',@GuestId,N' IsTest=',@IsTest),@Admin);
  SELECT 'OK' AS Status;
END
GO
/* מוחק נתוני נקודות ומשימות רק של משתמשי בדיקה (IsTest=1). 1) ספירה 2) קבצים למחיקה מהאחסון */
CREATE OR ALTER PROC dbo.usp_AdminResetTestData @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @t TABLE(GuestId INT PRIMARY KEY);
  INSERT @t SELECT GuestId FROM dbo.Guests WHERE IsTest=1;
  DECLARE @files TABLE(MediaKey VARCHAR(64));
  INSERT @files SELECT DISTINCT MediaKey FROM dbo.MissionSubmissions WHERE MediaKey IS NOT NULL AND GuestId IN (SELECT GuestId FROM @t);
  DECLARE @subs INT, @txns INT;
  BEGIN TRAN;
  DELETE dbo.ContentPublications WHERE SubmissionId IN (SELECT SubmissionId FROM dbo.MissionSubmissions WHERE GuestId IN (SELECT GuestId FROM @t));
  DELETE dbo.MissionSubmissionReviews WHERE SubmissionId IN (SELECT SubmissionId FROM dbo.MissionSubmissions WHERE GuestId IN (SELECT GuestId FROM @t));
  DELETE dbo.MissionSubmissions WHERE GuestId IN (SELECT GuestId FROM @t);
  SET @subs=@@ROWCOUNT;
  DELETE dbo.Notifications WHERE GuestId IN (SELECT GuestId FROM @t);
  DELETE dbo.PointTransactions WHERE ReversalOfId IS NOT NULL AND GuestId IN (SELECT GuestId FROM @t);
  SET @txns=@@ROWCOUNT;
  DELETE dbo.PointTransactions WHERE GuestId IN (SELECT GuestId FROM @t);
  SET @txns+=@@ROWCOUNT;
  DELETE dbo.PointWallets WHERE GuestId IN (SELECT GuestId FROM @t);
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('ResetTestData',CONCAT(N'Guests=',(SELECT COUNT(*) FROM @t),N' Submissions=',@subs,N' Txns=',@txns),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, (SELECT COUNT(*) FROM @t) AS Guests, @subs AS Submissions, @txns AS Transactions;
  SELECT MediaKey FROM @files;
END
GO
/* דשבורד נקודות (בלי משתמשי בדיקה). 1) סיכום 2) פעילות אחרונה */
CREATE OR ALTER PROC dbo.usp_AdminPointsDashboard AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @real TABLE(GuestId INT PRIMARY KEY);
  INSERT @real SELECT GuestId FROM dbo.Guests WHERE IsTest=0;
  SELECT
    (SELECT COUNT(*) FROM dbo.Guests WHERE IsTest=0 AND IsActive=1) AS Guests,
    (SELECT COUNT(DISTINCT t.GuestId) FROM dbo.PointTransactions t JOIN @real r ON r.GuestId=t.GuestId) AS WithPoints,
    ISNULL((SELECT SUM(t.Amount) FROM dbo.PointTransactions t JOIN @real r ON r.GuestId=t.GuestId
            WHERE t.Type IN ('MissionReward','GameReward','AdminBonus')),0) AS Granted,
    ISNULL((SELECT -SUM(t.Amount) FROM dbo.PointTransactions t JOIN @real r ON r.GuestId=t.GuestId
            WHERE t.Type IN ('RewardPurchase','RaffleTicket','AuctionWin')),0) AS Spent,
    ISNULL((SELECT SUM(t.Amount) FROM dbo.PointTransactions t JOIN @real r ON r.GuestId=t.GuestId WHERE t.CountsTowardGoal=1),0) AS GoalPoints,
    ISNULL((SELECT SUM(w.Balance) FROM dbo.PointWallets w JOIN @real r ON r.GuestId=w.GuestId),0) AS InWallets,
    (SELECT COUNT(*) FROM dbo.Missions WHERE IsActive=1) AS ActiveMissions,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE Status='PendingApproval') AS Pending,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE Status='RequiresRevision') AS Revision,
    (SELECT COUNT(*) FROM dbo.MissionSubmissions s JOIN @real r ON r.GuestId=s.GuestId WHERE s.Status='Approved') AS Approved;

  SELECT TOP 25 * FROM (
    SELECT 'Txn' AS Kind, t.CreatedAt AS At, g.FullName AS GuestName, t.Description AS Text, t.Amount, t.Type AS Detail, g.IsTest
    FROM dbo.PointTransactions t JOIN dbo.Guests g ON g.GuestId=t.GuestId
    UNION ALL
    SELECT 'Submission', s.CreatedAt, g.FullName, m.Title, NULL, s.Status, g.IsTest
    FROM dbo.MissionSubmissions s JOIN dbo.Guests g ON g.GuestId=s.GuestId JOIN dbo.Missions m ON m.MissionId=s.MissionId
  ) x ORDER BY At DESC;
END
GO
/* הודעה לכל המוזמנים הפעילים. מחזיר כמה נשלחו */
CREATE OR ALTER PROC dbo.usp_AdminBroadcast @Title NVARCHAR(120), @Body NVARCHAR(500)=NULL, @Link NVARCHAR(200)=NULL, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @Title=NULLIF(LTRIM(RTRIM(@Title)),N'');
  IF @Title IS NULL BEGIN SELECT 'BadValue' AS Status, 0 AS Sent; RETURN; END
  IF @Link IS NOT NULL AND @Link NOT LIKE N'/%' SET @Link=NULL;
  BEGIN TRAN;
  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    SELECT GuestId,'Broadcast',@Title,NULLIF(LTRIM(RTRIM(@Body)),N''),@Link FROM dbo.Guests WHERE IsActive=1;
  DECLARE @n INT=@@ROWCOUNT;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('Broadcast',LEFT(CONCAT(N'Sent=',@n,N' ',@Title),400),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, @n AS Sent;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminGetPointsSettings AS
BEGIN
  SET NOCOUNT ON;
  SELECT SettingKey, SettingValue FROM dbo.Settings
  WHERE SettingKey IN ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','PointsCurrencyName','AdminLockMinutes','MissionMaxTextLength','PointsPausedWindows');
END
GO
/* @Json: {"PointsEnabled":"1",...}. רק המפתחות שנשלחו. Status: OK | BadKey | BadValue, Field */
CREATE OR ALTER PROC dbo.usp_AdminSavePointsSettings @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, CAST(NULL AS VARCHAR(50)) AS Field; RETURN; END
  DECLARE @s TABLE(k VARCHAR(50) PRIMARY KEY, v NVARCHAR(MAX) NULL);
  INSERT @s SELECT [key], NULLIF(LTRIM(RTRIM([value])),N'') FROM OPENJSON(@Json);
  DECLARE @bad VARCHAR(50)=(SELECT TOP 1 k FROM @s WHERE k NOT IN
    ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','PointsCurrencyName','AdminLockMinutes','MissionMaxTextLength','PointsPausedWindows'));
  IF @bad IS NOT NULL BEGIN SELECT 'BadKey' AS Status, @bad AS Field; RETURN; END
  SELECT TOP 1 @bad=k FROM @s WHERE
       (k IN ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled') AND ISNULL(v,'') NOT IN (N'0',N'1'))
    OR (k='PointsCurrencyName' AND (v IS NULL OR LEN(v)>30))
    OR (k='AdminLockMinutes' AND (TRY_CONVERT(INT,v) IS NULL OR TRY_CONVERT(INT,v) NOT BETWEEN 1 AND 60))
    OR (k='MissionMaxTextLength' AND (TRY_CONVERT(INT,v) IS NULL OR TRY_CONVERT(INT,v) NOT BETWEEN 50 AND 2000))
    OR (k='PointsPausedWindows' AND v IS NOT NULL AND (LEN(v)>400 OR ISJSON(v)<>1 OR LEFT(v,1)<>N'['
        OR EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(v)=1 THEN v END) WITH(f NVARCHAR(40) '$.from', t NVARCHAR(40) '$.to') w
                  WHERE dbo.fn_UtcFromIso(w.f) IS NULL OR dbo.fn_UtcFromIso(w.t) IS NULL OR dbo.fn_UtcFromIso(w.t)<=dbo.fn_UtcFromIso(w.f))));
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field; RETURN; END
  BEGIN TRAN;
  UPDATE t SET SettingValue=s.v FROM dbo.Settings t JOIN @s s ON s.k=t.SettingKey;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SavePointsSettings',LEFT(@Json,400),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(50)) AS Field;
END
GO
