-- עין טובה: השלמות לאפיון הנקודות. בטוח להריץ שוב. להריץ אחרי 029.
-- 1) התראה על משימה חדשה: Missions.AnnouncedAt + usp_PointsAnnounceMissions (נקראת בשמירת משימה ומ־PointsAutoSync כל דקה,
--    כך שגם משימה שנפתחת בשעה מתוזמנת מודיעה). רק Manual (לבזק יש התראה משלה). משימות קיימות מסומנות כ"הודיעו" כדי שלא תצא הצפה.
-- 2) משימה אוטומטית "ענה נכון על שאלה" (AutoEvent='CorrectAnswer'), פעם אחת למוזמן.
--    מגדיר מחדש את usp_AdminSaveMission (מ־024) ואת usp_PointsSyncAuto (מ־023): שינוי בהן מעכשיו רק כאן.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
IF COL_LENGTH('dbo.Missions','AnnouncedAt') IS NULL
BEGIN
  ALTER TABLE dbo.Missions ADD AnnouncedAt DATETIME2 NULL;
  EXEC('UPDATE dbo.Missions SET AnnouncedAt=SYSUTCDATETIME()');
END
GO
/* מודיע לקהל של כל משימה רגילה שנפתחה עכשיו ועוד לא הודיעו עליה. מחזיר כמה משימות הודיעו (0 = אין מה לשלוח) */
CREATE OR ALTER PROC dbo.usp_PointsAnnounceMissions AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('MissionsEnabled')=0 BEGIN SELECT 0 AS Announced; RETURN; END
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  DECLARE @m TABLE(MissionId INT PRIMARY KEY, Title NVARCHAR(120), Pts INT);
  BEGIN TRAN;
  -- תפיסה אטומית: שני שרתים / שתי קריאות במקביל לא מודיעים פעמיים
  UPDATE dbo.Missions SET AnnouncedAt=@now
  OUTPUT inserted.MissionId, inserted.Title, CAST(ROUND(inserted.Points*inserted.Multiplier,0) AS INT) INTO @m
  WHERE AnnouncedAt IS NULL AND IsActive=1 AND Kind='Manual'
    AND (OpensAt IS NULL OR OpensAt<=@now) AND (ClosesAt IS NULL OR ClosesAt>@now);
  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    SELECT g.GuestId,'MissionNew',N'משימה חדשה',
      CASE WHEN m.Pts>0 THEN CONCAT(m.Title,N' · ',m.Pts,N' נקודות') ELSE m.Title END, CONCAT(N'/missions/',m.MissionId)
    FROM @m m JOIN dbo.Guests g ON g.IsActive=1
    WHERE EXISTS(SELECT 1 FROM dbo.fn_GuestMissions(g.GuestId) v WHERE v.MissionId=m.MissionId);
  COMMIT;
  SELECT COUNT(*) AS Announced FROM @m;
END
GO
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
    WHEN @kind NOT IN ('Manual','Auto','Flash') THEN 'kind'
    WHEN @kind IN ('Manual','Flash') AND @input NOT IN ('ShortText','LongText','Image','Audio','SongLink','Choice','SimpleConfirm') THEN 'inputType'
    WHEN @kind='Auto' AND ISNULL(@event,'') NOT IN ('GameStarted','GameFinished','CorrectAnswer') THEN 'autoEvent'
    WHEN @opensS IS NOT NULL AND @opensS<>N'' AND @opens IS NULL THEN 'opensAt'
    WHEN @closesS IS NOT NULL AND @closesS<>N'' AND @closes IS NULL THEN 'closesAt'
    WHEN @opens IS NOT NULL AND @closes IS NOT NULL AND @closes<=@opens THEN 'closesAt'
    WHEN @maxPer<1 OR @maxPer>100 THEN 'maxPerParticipant'
    WHEN @maxTotal IS NOT NULL AND @maxTotal<1 THEN 'maxTotal'
    WHEN @mult<=0 OR @mult>10 THEN 'multiplier'
    WHEN @kind IN ('Manual','Flash') AND @input='Choice' AND (SELECT COUNT(*) FROM OPENJSON(@cfg,'$.choices') WHERE LEN(LTRIM(RTRIM([value])))>0)<2 THEN 'choices'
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
  -- בזק: נפתחת רק מ"הפעלת בזק" (usp_AdminLaunchFlash), עם זמן קצוב
  IF @kind='Flash' AND (@opens IS NULL OR @closes IS NULL) SET @active=0;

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
      AND (m.AutoEvent='GameStarted' OR (m.AutoEvent='GameFinished' AND a.FinishedAt IS NOT NULL)
           OR (m.AutoEvent='CorrectAnswer' AND EXISTS(SELECT 1 FROM dbo.AttemptQuestions q WHERE q.AttemptId=a.AttemptId AND q.IsCorrect=1)))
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
