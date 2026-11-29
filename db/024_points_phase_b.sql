-- עין טובה: נקודות, שלב ב׳. חנות תגמולים (עם שריון נקודות), מתנות בין משתתפים (הקדשה באישור),
-- יעד משפחתי ואבני דרך, משימות בזק, וקיר תוכן למסך באולם. להריץ אחרי 023. בטוח להריץ שוב.
-- תוספתי: טבלאות חדשות ושורות Settings (כל הדגלים כבויים). פרוצדורות שמוגדרות כאן מחדש (משימות בזק, דגלים חדשים):
-- fn_GuestMissionState, usp_SubmitMission, usp_AdminSaveMission, usp_GetPointsConfig, usp_AdminGetPointsSettings,
-- usp_AdminSavePointsSettings. שינוי בהן מעכשיו רק כאן.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO

/* ===== חנות תגמולים ===== */
IF OBJECT_ID('dbo.Rewards') IS NULL
CREATE TABLE dbo.Rewards(
  RewardId INT IDENTITY PRIMARY KEY,
  Name NVARCHAR(120) NOT NULL,
  Description NVARCHAR(1000) NULL,
  ImageUrl NVARCHAR(300) NULL,              -- /media/images/... (העלאת מנהל)
  Price INT NOT NULL,
  Stock INT NULL,                           -- NULL = בלי הגבלה
  MaxPerParticipant INT NULL,               -- NULL = בלי הגבלה
  AvailableFrom DATETIME2 NULL,
  AvailableTo DATETIME2 NULL,
  RequiresApproval BIT NOT NULL DEFAULT 0,  -- 1 = הנקודות נשמרות בצד (Reserved) עד אישור מנהל
  IsActive BIT NOT NULL DEFAULT 0,
  IsSecret BIT NOT NULL DEFAULT 0,          -- לא מופיע לפני AvailableFrom
  SortOrder INT NOT NULL DEFAULT 0,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  UpdatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_Rewards_Price CHECK (Price > 0 AND Price <= 1000000),
  CONSTRAINT CK_Rewards_Stock CHECK (Stock IS NULL OR Stock >= 0),
  CONSTRAINT CK_Rewards_Max CHECK (MaxPerParticipant IS NULL OR MaxPerParticipant >= 1));
GO
IF OBJECT_ID('dbo.RewardRedemptions') IS NULL
CREATE TABLE dbo.RewardRedemptions(
  RedemptionId INT IDENTITY PRIMARY KEY,
  RewardId INT NOT NULL REFERENCES dbo.Rewards(RewardId),
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  Price INT NOT NULL,
  Status VARCHAR(12) NOT NULL,              -- Pending (מחכה לאישור, נקודות שמורות) | Approved (לאספקה) | Delivered | Rejected
  IdempotencyKey VARCHAR(100) NOT NULL,
  Note NVARCHAR(300) NULL,
  AdminName NVARCHAR(50) NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  DecidedAt DATETIME2 NULL,
  DeliveredAt DATETIME2 NULL,
  CONSTRAINT CK_RewardRedemptions_Status CHECK (Status IN ('Pending','Approved','Delivered','Rejected')));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_RewardRedemptions_Key')
  CREATE UNIQUE INDEX UX_RewardRedemptions_Key ON dbo.RewardRedemptions(GuestId, IdempotencyKey);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_RewardRedemptions_Status')
  CREATE INDEX IX_RewardRedemptions_Status ON dbo.RewardRedemptions(Status, CreatedAt);
GO

/* ===== מתנות ===== */
IF OBJECT_ID('dbo.PointTransfers') IS NULL
CREATE TABLE dbo.PointTransfers(
  TransferId INT IDENTITY PRIMARY KEY,
  FromGuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  ToGuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  Amount INT NOT NULL,
  Message NVARCHAR(300) NULL,
  MessageStatus VARCHAR(10) NOT NULL DEFAULT 'None',  -- None | Pending | Approved | Hidden
  IsAnonymous BIT NOT NULL DEFAULT 0,
  IdempotencyKey VARCHAR(100) NOT NULL,
  ReviewedBy NVARCHAR(50) NULL,
  ReviewedAt DATETIME2 NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_PointTransfers_Amount CHECK (Amount > 0),
  CONSTRAINT CK_PointTransfers_NotSelf CHECK (FromGuestId <> ToGuestId),
  CONSTRAINT CK_PointTransfers_Msg CHECK (MessageStatus IN ('None','Pending','Approved','Hidden')));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_PointTransfers_Key')
  CREATE UNIQUE INDEX UX_PointTransfers_Key ON dbo.PointTransfers(FromGuestId, IdempotencyKey);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_PointTransfers_From')
  CREATE INDEX IX_PointTransfers_From ON dbo.PointTransfers(FromGuestId, CreatedAt);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_PointTransfers_To')
  CREATE INDEX IX_PointTransfers_To ON dbo.PointTransfers(ToGuestId, CreatedAt);
GO

/* ===== יעד משפחתי: יעד אחד (GoalTarget) ואבני דרך. ReachedAt נרשם פעם אחת ===== */
IF OBJECT_ID('dbo.FamilyGoalMilestones') IS NULL
CREATE TABLE dbo.FamilyGoalMilestones(
  MilestoneId INT IDENTITY PRIMARY KEY,
  Threshold INT NOT NULL,
  Title NVARCHAR(120) NOT NULL,
  Message NVARCHAR(400) NULL,               -- ההפתעה: נחשפת רק כשמגיעים
  ReachedAt DATETIME2 NULL,
  CONSTRAINT CK_FamilyGoalMilestones_Threshold CHECK (Threshold > 0));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_FamilyGoalMilestones_Threshold')
  CREATE UNIQUE INDEX UX_FamilyGoalMilestones_Threshold ON dbo.FamilyGoalMilestones(Threshold);
GO

MERGE dbo.Settings AS t USING (VALUES
  ('GoalTarget',N'70000',N'היעד המשפחתי (סך הנקודות מפעילות)'),
  ('GiftMin',N'10',N'מתנה: מינימום נקודות'),
  ('GiftMax',N'500',N'מתנה: מקסימום נקודות'),
  ('GiftDailyLimit',N'5',N'מתנה: כמה מתנות למשתתף ב־24 שעות'),
  ('GiftAllowAnonymous',N'0',N'1 = מותר לתת מתנה בעילום שם'),
  ('GiftRequireApproval',N'1',N'1 = ההקדשה מוצגת למקבל רק אחרי אישור מנהל')
) AS s(k,v,n) ON t.SettingKey=s.k
WHEN NOT MATCHED THEN INSERT(SettingKey,SettingValue,Note) VALUES(s.k,s.v,s.n);
GO

/* ===== שריון נקודות (Reserved). רק בתוך טרנזקציה. @Amount חיובי = שריון, שלילי = שחרור =====
   @Status: OK | Insufficient (אין מספיק פנוי / אין מה לשחרר) */
CREATE OR ALTER PROC dbo.usp_PointsHold @GuestId INT, @Amount INT, @Status VARCHAR(20) OUTPUT AS
BEGIN
  SET NOCOUNT ON;
  IF @@TRANCOUNT=0 THROW 50001, 'usp_PointsHold must run inside a transaction', 1;
  IF NOT EXISTS(SELECT 1 FROM dbo.PointWallets WITH (UPDLOCK,HOLDLOCK) WHERE GuestId=@GuestId)
    INSERT dbo.PointWallets(GuestId) VALUES(@GuestId);
  UPDATE dbo.PointWallets SET Reserved=Reserved+@Amount, UpdatedAt=SYSUTCDATETIME()
  WHERE GuestId=@GuestId AND ((@Amount>0 AND Balance-Reserved>=@Amount) OR (@Amount<0 AND Reserved>=-@Amount));
  SET @Status=CASE WHEN @@ROWCOUNT=1 THEN 'OK' ELSE 'Insufficient' END;
END
GO

/* ===== יעד ===== */
CREATE OR ALTER FUNCTION dbo.fn_GoalPoints() RETURNS INT AS
BEGIN
  RETURN ISNULL((SELECT SUM(t.Amount) FROM dbo.PointTransactions t JOIN dbo.Guests g ON g.GuestId=t.GuestId
                 WHERE t.CountsTowardGoal=1 AND g.IsTest=0),0);
END
GO
/* 1) יעד ומצב 2) אבני דרך (ההודעה רק למי שהגיעו אליה) */
CREATE OR ALTER PROC dbo.usp_GetGoal AS
BEGIN
  SET NOCOUNT ON;
  SELECT dbo.fn_FlagOn('GoalEnabled') AS Enabled, ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GoalTarget')),70000) AS Target,
    dbo.fn_GoalPoints() AS Progress;
  SELECT MilestoneId, Threshold, Title, CASE WHEN ReachedAt IS NOT NULL THEN Message END AS Message, ReachedAt
  FROM dbo.FamilyGoalMilestones ORDER BY Threshold;
END
GO
/* מנהל: היעד עם כל ההודעות (גם של אבני דרך שעוד לא הושגו). 1) יעד 2) אבני דרך */
CREATE OR ALTER PROC dbo.usp_AdminGetGoal AS
BEGIN
  SET NOCOUNT ON;
  SELECT dbo.fn_FlagOn('GoalEnabled') AS Enabled, ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GoalTarget')),70000) AS Target,
    dbo.fn_GoalPoints() AS Progress;
  SELECT MilestoneId, Threshold, Title, Message, ReachedAt FROM dbo.FamilyGoalMilestones ORDER BY Threshold;
END
GO
/* אבני דרך שהושגו עכשיו. UPDATE ... WHERE ReachedAt IS NULL: גם בעומס, כל אבן דרך נרשמת פעם אחת,
   ורק מי שעדכן אותה מקבל אותה בחזרה (ושולח התראה) */
CREATE OR ALTER PROC dbo.usp_GoalCheckMilestones AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @r TABLE(MilestoneId INT, Threshold INT, Title NVARCHAR(120), Message NVARCHAR(400));
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('GoalEnabled')=0
  BEGIN SELECT MilestoneId, Threshold, Title, Message FROM @r; RETURN; END
  DECLARE @sum INT=dbo.fn_GoalPoints();
  BEGIN TRAN;
  UPDATE dbo.FamilyGoalMilestones SET ReachedAt=SYSUTCDATETIME()
  OUTPUT inserted.MilestoneId, inserted.Threshold, inserted.Title, inserted.Message INTO @r
  WHERE ReachedAt IS NULL AND Threshold<=@sum;
  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    SELECT g.GuestId,'Milestone',CONCAT(N'הגענו ל־',FORMAT(r.Threshold,'N0'),N' נקודות!'),COALESCE(r.Message,r.Title),N'/me'
    FROM @r r CROSS JOIN dbo.Guests g WHERE g.IsActive=1;
  COMMIT;
  SELECT MilestoneId, Threshold, Title, Message FROM @r ORDER BY Threshold;
END
GO
/* @Json: {"target":70000,"milestones":[{"threshold":10000,"title":"...","message":"..."}]}
   מחליף את כל אבני הדרך. אבן דרך עם אותו סף שכבר הושגה נשארת "הושגה" (לא נשלחת שוב). Status: OK | BadValue, Field */
CREATE OR ALTER PROC dbo.usp_AdminSaveGoal @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, 'json' AS Field; RETURN; END
  DECLARE @target INT=TRY_CONVERT(INT,JSON_VALUE(@Json,'$.target'));
  DECLARE @m TABLE(Threshold INT NULL, Title NVARCHAR(200) NULL, Message NVARCHAR(MAX) NULL);
  INSERT @m SELECT threshold, NULLIF(LTRIM(RTRIM(title)),N''), NULLIF(LTRIM(RTRIM(message)),N'')
  FROM OPENJSON(@Json,'$.milestones') WITH(threshold INT, title NVARCHAR(200), message NVARCHAR(MAX));
  DECLARE @bad VARCHAR(30)=CASE
    WHEN @target IS NULL OR @target<1 OR @target>100000000 THEN 'target'
    WHEN EXISTS(SELECT 1 FROM @m WHERE Threshold IS NULL OR Threshold<1 OR Threshold>@target) THEN 'threshold'
    WHEN EXISTS(SELECT 1 FROM @m WHERE Title IS NULL OR LEN(Title)>120) THEN 'title'
    WHEN EXISTS(SELECT 1 FROM @m WHERE LEN(ISNULL(Message,N''))>400) THEN 'message'
    WHEN (SELECT COUNT(*) FROM @m)<>(SELECT COUNT(DISTINCT Threshold) FROM @m) THEN 'threshold'
    ELSE NULL END;
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field; RETURN; END
  BEGIN TRAN;
  DECLARE @old TABLE(Threshold INT PRIMARY KEY, ReachedAt DATETIME2 NULL);
  INSERT @old SELECT Threshold, ReachedAt FROM dbo.FamilyGoalMilestones WITH (UPDLOCK,HOLDLOCK);
  DELETE dbo.FamilyGoalMilestones;
  INSERT dbo.FamilyGoalMilestones(Threshold,Title,Message,ReachedAt)
    SELECT m.Threshold, m.Title, m.Message, o.ReachedAt FROM @m m LEFT JOIN @old o ON o.Threshold=m.Threshold;
  UPDATE dbo.Settings SET SettingValue=CONVERT(NVARCHAR(20),@target) WHERE SettingKey='GoalTarget';
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SaveGoal',LEFT(@Json,400),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field;
END
GO

/* ===== חנות: מוזמן ===== */
/* State: Available | Locked (עוד לא) | Closed | SoldOut | LimitReached */
CREATE OR ALTER PROC dbo.usp_GetRewards @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  SELECT r.RewardId, r.Name, r.Description, r.ImageUrl, r.Price, r.Stock, r.MaxPerParticipant, r.AvailableFrom, r.AvailableTo,
    r.RequiresApproval, ISNULL(u.Mine,0) AS Mine,
    CASE
      WHEN r.AvailableFrom > @now THEN 'Locked'
      WHEN r.AvailableTo <= @now THEN 'Closed'
      WHEN r.Stock = 0 THEN 'SoldOut'
      WHEN r.MaxPerParticipant IS NOT NULL AND ISNULL(u.Mine,0) >= r.MaxPerParticipant THEN 'LimitReached'
      ELSE 'Available' END AS State
  FROM dbo.Rewards r
  OUTER APPLY (SELECT COUNT(*) AS Mine FROM dbo.RewardRedemptions x
               WHERE x.RewardId=r.RewardId AND x.GuestId=@GuestId AND x.Status<>'Rejected') u
  WHERE r.IsActive=1 AND NOT (r.IsSecret=1 AND r.AvailableFrom > @now)
  ORDER BY r.SortOrder, r.Price, r.RewardId;
END
GO
CREATE OR ALTER PROC dbo.usp_GetMyRedemptions @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT x.RedemptionId, x.RewardId, r.Name, x.Price, x.Status, x.Note, x.CreatedAt, x.DecidedAt, x.DeliveredAt
  FROM dbo.RewardRedemptions x JOIN dbo.Rewards r ON r.RewardId=x.RewardId
  WHERE x.GuestId=@GuestId ORDER BY x.RedemptionId DESC;
END
GO
/* קנייה. בלי אישור: חיוב מיד (Approved = לאספקה). עם אישור: הנקודות נשמרות בצד (Pending).
   Status: OK | Disabled | Paused | NotFound | NotOpen | Closed | SoldOut | LimitReached | Insufficient. אותו @Key = אותה קנייה */
CREATE OR ALTER PROC dbo.usp_RedeemReward @GuestId INT, @RewardId INT, @Key VARCHAR(100) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @rid INT, @st VARCHAR(20), @txn INT;
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('RewardsEnabled')=0 BEGIN SELECT 'Disabled' AS Status; RETURN; END
  IF dbo.fn_PointsPaused()=1 BEGIN SELECT 'Paused' AS Status; RETURN; END
  IF NOT EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@GuestId AND IsActive=1) BEGIN SELECT 'NotFound' AS Status; RETURN; END

  BEGIN TRAN;
  DECLARE @price INT, @name NVARCHAR(120), @appr BIT, @active BIT, @secret BIT, @from DATETIME2, @to DATETIME2, @max INT;
  SELECT @price=Price, @name=Name, @appr=RequiresApproval, @active=IsActive, @secret=IsSecret, @from=AvailableFrom, @to=AvailableTo, @max=MaxPerParticipant
  FROM dbo.Rewards WITH (UPDLOCK,ROWLOCK) WHERE RewardId=@RewardId;

  SELECT @rid=RedemptionId FROM dbo.RewardRedemptions WHERE GuestId=@GuestId AND IdempotencyKey=@Key;
  IF @rid IS NOT NULL
  BEGIN
    COMMIT;
    SELECT 'OK' AS Status, CAST(1 AS BIT) AS Duplicate, RedemptionId, Status AS RedemptionStatus, Price FROM dbo.RewardRedemptions WHERE RedemptionId=@rid;
    RETURN;
  END
  IF @price IS NULL OR @active=0 OR (@secret=1 AND @from>@now) BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  IF @from > @now BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
  IF @to <= @now BEGIN ROLLBACK; SELECT 'Closed' AS Status; RETURN; END
  IF @max IS NOT NULL AND (SELECT COUNT(*) FROM dbo.RewardRedemptions WHERE RewardId=@RewardId AND GuestId=@GuestId AND Status<>'Rejected')>=@max
    BEGIN ROLLBACK; SELECT 'LimitReached' AS Status; RETURN; END
  UPDATE dbo.Rewards SET Stock=Stock-1, UpdatedAt=@now WHERE RewardId=@RewardId AND (Stock IS NULL OR Stock>0);
  IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'SoldOut' AS Status; RETURN; END

  INSERT dbo.RewardRedemptions(RewardId,GuestId,Price,Status,IdempotencyKey)
  VALUES(@RewardId,@GuestId,@price,CASE WHEN @appr=1 THEN 'Pending' ELSE 'Approved' END,@Key);
  SET @rid=SCOPE_IDENTITY();
  IF @appr=1
    EXEC dbo.usp_PointsHold @GuestId,@price,@st OUTPUT;
  ELSE
  BEGIN
    DECLARE @k VARCHAR(100)=CONCAT('redeem:',@rid), @neg INT=-@price;
    EXEC dbo.usp_PointsPost @GuestId,'RewardPurchase',@neg,'Redemption',@rid,@k,0,@name,NULL,NULL,@txn OUTPUT,@st OUTPUT;
  END
  IF @st<>'OK' BEGIN ROLLBACK; SELECT 'Insufficient' AS Status; RETURN; END
  COMMIT;
  SELECT 'OK' AS Status, CAST(0 AS BIT) AS Duplicate, RedemptionId, Status AS RedemptionStatus, Price FROM dbo.RewardRedemptions WHERE RedemptionId=@rid;
END
GO

/* ===== חנות: מנהל ===== */
CREATE OR ALTER PROC dbo.usp_AdminListRewards AS
BEGIN
  SET NOCOUNT ON;
  SELECT r.*,
    (SELECT COUNT(*) FROM dbo.RewardRedemptions x WHERE x.RewardId=r.RewardId AND x.Status<>'Rejected') AS Redeemed,
    (SELECT COUNT(*) FROM dbo.RewardRedemptions x WHERE x.RewardId=r.RewardId AND x.Status='Pending') AS Pending
  FROM dbo.Rewards r ORDER BY r.SortOrder, r.RewardId;
END
GO
/* @Json: {"rewardId":null|n,"name":"...","description":"...","imageUrl":null,"price":200,"stock":null,"maxPerParticipant":1,
   "availableFrom":null,"availableTo":null,"requiresApproval":false,"isActive":true,"isSecret":false,"sortOrder":0} */
CREATE OR ALTER PROC dbo.usp_AdminSaveReward @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, 'json' AS Field, CAST(NULL AS INT) AS RewardId; RETURN; END
  DECLARE @id INT, @name NVARCHAR(200), @desc NVARCHAR(MAX), @img NVARCHAR(300), @price INT, @stock INT, @max INT,
    @fromS NVARCHAR(40), @toS NVARCHAR(40), @appr BIT, @active BIT, @secret BIT, @sort INT;
  SELECT @id=rewardId, @name=NULLIF(LTRIM(RTRIM(name)),N''), @desc=NULLIF(LTRIM(RTRIM(description)),N''), @img=NULLIF(imageUrl,N''),
    @price=price, @stock=stock, @max=maxPerParticipant, @fromS=availableFrom, @toS=availableTo, @appr=ISNULL(requiresApproval,0),
    @active=ISNULL(isActive,0), @secret=ISNULL(isSecret,0), @sort=ISNULL(sortOrder,0)
  FROM OPENJSON(@Json) WITH(rewardId INT, name NVARCHAR(200), description NVARCHAR(MAX), imageUrl NVARCHAR(300), price INT, stock INT,
    maxPerParticipant INT, availableFrom NVARCHAR(40), availableTo NVARCHAR(40), requiresApproval BIT, isActive BIT, isSecret BIT, sortOrder INT);
  DECLARE @from DATETIME2=dbo.fn_UtcFromIso(@fromS), @to DATETIME2=dbo.fn_UtcFromIso(@toS);
  DECLARE @bad VARCHAR(30)=CASE
    WHEN @name IS NULL OR LEN(@name)>120 THEN 'name'
    WHEN LEN(ISNULL(@desc,N''))>1000 THEN 'description'
    WHEN @price IS NULL OR @price<1 OR @price>1000000 THEN 'price'
    WHEN @stock IS NOT NULL AND @stock<0 THEN 'stock'
    WHEN @max IS NOT NULL AND @max<1 THEN 'maxPerParticipant'
    WHEN @fromS IS NOT NULL AND @fromS<>N'' AND @from IS NULL THEN 'availableFrom'
    WHEN @toS IS NOT NULL AND @toS<>N'' AND @to IS NULL THEN 'availableTo'
    WHEN @from IS NOT NULL AND @to IS NOT NULL AND @to<=@from THEN 'availableTo'
    WHEN @img IS NOT NULL AND @img NOT LIKE N'/media/%' THEN 'imageUrl'
    ELSE NULL END;
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field, @id AS RewardId; RETURN; END
  BEGIN TRAN;
  IF @id IS NULL
  BEGIN
    INSERT dbo.Rewards(Name,Description,ImageUrl,Price,Stock,MaxPerParticipant,AvailableFrom,AvailableTo,RequiresApproval,IsActive,IsSecret,SortOrder)
    VALUES(@name,@desc,@img,@price,@stock,@max,@from,@to,@appr,@active,@secret,@sort);
    SET @id=SCOPE_IDENTITY();
  END
  ELSE
  BEGIN
    UPDATE dbo.Rewards SET Name=@name, Description=@desc, ImageUrl=@img, Price=@price, Stock=@stock, MaxPerParticipant=@max,
      AvailableFrom=@from, AvailableTo=@to, RequiresApproval=@appr, IsActive=@active, IsSecret=@secret, SortOrder=@sort, UpdatedAt=SYSUTCDATETIME()
    WHERE RewardId=@id;
    IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotFound' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS RewardId; RETURN; END
  END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SaveReward',CONCAT(N'RewardId=',@id),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS RewardId;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminDeleteReward @RewardId INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF EXISTS(SELECT 1 FROM dbo.RewardRedemptions WHERE RewardId=@RewardId) BEGIN SELECT 'Used' AS Status; RETURN; END
  BEGIN TRAN;
  DELETE dbo.Rewards WHERE RewardId=@RewardId;
  IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('DeleteReward',CONCAT(N'RewardId=',@RewardId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminListRedemptions @Status VARCHAR(12)=NULL AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP 300 x.RedemptionId, x.RewardId, r.Name AS RewardName, x.GuestId, g.FullName AS GuestName, f.Name AS FamilyName, g.IsTest,
    x.Price, x.Status, x.Note, x.AdminName, x.CreatedAt, x.DecidedAt, x.DeliveredAt
  FROM dbo.RewardRedemptions x JOIN dbo.Rewards r ON r.RewardId=x.RewardId
  JOIN dbo.Guests g ON g.GuestId=x.GuestId JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  WHERE @Status IS NULL OR x.Status=@Status
  ORDER BY CASE x.Status WHEN 'Pending' THEN 0 WHEN 'Approved' THEN 1 ELSE 2 END, x.CreatedAt;
  SELECT Status, COUNT(*) AS Count FROM dbo.RewardRedemptions GROUP BY Status;
END
GO
/* @Decision: Approve (Pending → Approved: חיוב מהשריון) | Reject (Pending: שחרור השריון; Approved: החזר מלא) | Deliver (Approved → Delivered).
   דחייה מחזירה גם את המלאי. Status: OK | NotFound | BadState | Insufficient */
CREATE OR ALTER PROC dbo.usp_AdminRedemptionDecide @RedemptionId INT, @Decision VARCHAR(10), @Note NVARCHAR(300)=NULL, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @Note=NULLIF(LTRIM(RTRIM(@Note)),N'');
  DECLARE @g INT, @st VARCHAR(12), @price INT, @rewardId INT, @name NVARCHAR(120), @ps VARCHAR(20), @txn INT,
    @k VARCHAR(100), @neg INT, @rel INT, @now DATETIME2=SYSUTCDATETIME();
  BEGIN TRAN;
  SELECT @g=x.GuestId, @st=x.Status, @price=x.Price, @rewardId=x.RewardId, @name=r.Name
  FROM dbo.RewardRedemptions x WITH (UPDLOCK,ROWLOCK) JOIN dbo.Rewards r ON r.RewardId=x.RewardId WHERE x.RedemptionId=@RedemptionId;
  IF @g IS NULL BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  SELECT @neg=-@price, @rel=-@price;

  IF @Decision='Approve' AND @st='Pending'
  BEGIN
    -- משחררים את השריון ומחייבים באותה טרנזקציה: הנקודות לא יוצאות לשימוש אחר בדרך
    EXEC dbo.usp_PointsHold @g,@rel,@ps OUTPUT;
    IF @ps='OK'
    BEGIN
      SET @k=CONCAT('redeem:',@RedemptionId);
      EXEC dbo.usp_PointsPost @g,'RewardPurchase',@neg,'Redemption',@RedemptionId,@k,0,@name,@Admin,NULL,@txn OUTPUT,@ps OUTPUT;
    END
    IF @ps<>'OK' BEGIN ROLLBACK; SELECT 'Insufficient' AS Status; RETURN; END
    UPDATE dbo.RewardRedemptions SET Status='Approved', DecidedAt=@now, AdminName=@Admin, Note=@Note WHERE RedemptionId=@RedemptionId;
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link) VALUES(@g,'RewardApproved',N'המימוש אושר',CONCAT(N'"',@name,N'" בדרך אליך'),N'/shop');
  END
  ELSE IF @Decision='Reject' AND @st IN ('Pending','Approved')
  BEGIN
    IF @st='Pending'
      EXEC dbo.usp_PointsHold @g,@rel,@ps OUTPUT;
    ELSE
    BEGIN
      SET @k=CONCAT('refund:',@RedemptionId);
      EXEC dbo.usp_PointsPost @g,'Refund',@price,'Redemption',@RedemptionId,@k,0,@name,@Admin,NULL,@txn OUTPUT,@ps OUTPUT;
      IF @ps='Duplicate' SET @ps='OK';
    END
    IF @ps<>'OK' BEGIN ROLLBACK; SELECT 'Insufficient' AS Status; RETURN; END
    UPDATE dbo.Rewards SET Stock=Stock+1 WHERE RewardId=@rewardId AND Stock IS NOT NULL;
    UPDATE dbo.RewardRedemptions SET Status='Rejected', DecidedAt=@now, AdminName=@Admin, Note=@Note WHERE RedemptionId=@RedemptionId;
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    VALUES(@g,'RewardRejected',N'הפעם לא נוכל לתת את התגמול',COALESCE(@Note,CONCAT(N'הנקודות על "',@name,N'" חזרו אליך')),N'/shop');
  END
  ELSE IF @Decision='Deliver' AND @st='Approved'
    UPDATE dbo.RewardRedemptions SET Status='Delivered', DeliveredAt=@now, AdminName=@Admin WHERE RedemptionId=@RedemptionId;
  ELSE
  BEGIN ROLLBACK; SELECT 'BadState' AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES(CONCAT(@Decision,'Redemption'),CONCAT(N'RedemptionId=',@RedemptionId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, @g AS GuestId;
END
GO

/* ===== מתנות: מוזמן ===== */
/* למי אפשר לתת (כל המוזמנים הפעילים חוץ ממני) */
CREATE OR ALTER PROC dbo.usp_GiftRecipients @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT g.GuestId, g.FullName, f.Name AS FamilyName
  FROM dbo.Guests g JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  WHERE g.IsActive=1 AND g.GuestId<>@GuestId
  ORDER BY f.SortOrder, f.Name, g.FullName;
END
GO
/* העברה: שתי תנועות (GiftSent, GiftReceived) באותה טרנזקציה, בלי ליצור נקודות חדשות ובלי לספור ביעד.
   הארנקים ננעלים לפי GuestId עולה (אין Deadlock בהעברות הפוכות).
   Status: OK | Disabled | Paused | Self | NotFound | BadAmount | DailyLimit | AnonymousOff | Insufficient. אותו @Key = אותה העברה */
CREATE OR ALTER PROC dbo.usp_SendGift
  @FromGuestId INT, @ToGuestId INT, @Amount INT, @Message NVARCHAR(400)=NULL, @Anonymous BIT=0, @Key VARCHAR(100)
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @Message=NULLIF(LTRIM(RTRIM(@Message)),N'');
  DECLARE @min INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GiftMin')),1), @max INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GiftMax')),500),
    @daily INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GiftDailyLimit')),5), @now DATETIME2=SYSUTCDATETIME();
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('GiftsEnabled')=0 BEGIN SELECT 'Disabled' AS Status; RETURN; END
  IF dbo.fn_PointsPaused()=1 BEGIN SELECT 'Paused' AS Status; RETURN; END
  IF @FromGuestId=@ToGuestId BEGIN SELECT 'Self' AS Status; RETURN; END
  IF NOT EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@ToGuestId AND IsActive=1)
     OR NOT EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@FromGuestId AND IsActive=1) BEGIN SELECT 'NotFound' AS Status; RETURN; END
  IF @Amount IS NULL OR @Amount<@min OR @Amount>@max BEGIN SELECT 'BadAmount' AS Status, @min AS Min, @max AS Max; RETURN; END
  IF @Anonymous=1 AND dbo.fn_FlagOn('GiftAllowAnonymous')=0 BEGIN SELECT 'AnonymousOff' AS Status; RETURN; END
  IF LEN(ISNULL(@Message,N''))>300 SET @Message=LEFT(@Message,300);

  DECLARE @lo INT=CASE WHEN @FromGuestId<@ToGuestId THEN @FromGuestId ELSE @ToGuestId END,
          @hi INT=CASE WHEN @FromGuestId<@ToGuestId THEN @ToGuestId ELSE @FromGuestId END, @x INT;
  BEGIN TRAN;
  -- נעילה בסדר קבוע: קודם הארנק עם המזהה הקטן
  IF NOT EXISTS(SELECT 1 FROM dbo.PointWallets WITH (UPDLOCK,HOLDLOCK) WHERE GuestId=@lo) INSERT dbo.PointWallets(GuestId) VALUES(@lo);
  SELECT @x=Balance FROM dbo.PointWallets WITH (UPDLOCK,ROWLOCK) WHERE GuestId=@lo;
  IF NOT EXISTS(SELECT 1 FROM dbo.PointWallets WITH (UPDLOCK,HOLDLOCK) WHERE GuestId=@hi) INSERT dbo.PointWallets(GuestId) VALUES(@hi);
  SELECT @x=Balance FROM dbo.PointWallets WITH (UPDLOCK,ROWLOCK) WHERE GuestId=@hi;

  DECLARE @tid INT=(SELECT TransferId FROM dbo.PointTransfers WHERE FromGuestId=@FromGuestId AND IdempotencyKey=@Key);
  IF @tid IS NOT NULL
  BEGIN
    COMMIT; SELECT 'OK' AS Status, CAST(1 AS BIT) AS Duplicate, @tid AS TransferId; RETURN;
  END
  IF (SELECT COUNT(*) FROM dbo.PointTransfers WHERE FromGuestId=@FromGuestId AND CreatedAt>DATEADD(HOUR,-24,@now))>=@daily
    BEGIN ROLLBACK; SELECT 'DailyLimit' AS Status, @daily AS Max; RETURN; END

  DECLARE @msgSt VARCHAR(10)=CASE WHEN @Message IS NULL THEN 'None' WHEN dbo.fn_FlagOn('GiftRequireApproval')=1 THEN 'Pending' ELSE 'Approved' END;
  INSERT dbo.PointTransfers(FromGuestId,ToGuestId,Amount,Message,MessageStatus,IsAnonymous,IdempotencyKey)
  VALUES(@FromGuestId,@ToGuestId,@Amount,@Message,@msgSt,@Anonymous,@Key);
  SET @tid=SCOPE_IDENTITY();

  DECLARE @fromName NVARCHAR(100)=(SELECT FullName FROM dbo.Guests WHERE GuestId=@FromGuestId),
          @toName NVARCHAR(100)=(SELECT FullName FROM dbo.Guests WHERE GuestId=@ToGuestId);
  DECLARE @neg INT=-@Amount, @k1 VARCHAR(100)=CONCAT('gift:',@tid,':sent'), @k2 VARCHAR(100)=CONCAT('gift:',@tid,':recv'),
    @d1 NVARCHAR(300)=CONCAT(N'מתנה ל',@toName), @d2 NVARCHAR(300)=CASE WHEN @Anonymous=1 THEN N'מתנה' ELSE CONCAT(N'מתנה מ',@fromName) END,
    @txn INT, @st VARCHAR(20);
  EXEC dbo.usp_PointsPost @FromGuestId,'GiftSent',@neg,'Transfer',@tid,@k1,0,@d1,NULL,NULL,@txn OUTPUT,@st OUTPUT;
  IF @st<>'OK' BEGIN ROLLBACK; SELECT 'Insufficient' AS Status; RETURN; END
  EXEC dbo.usp_PointsPost @ToGuestId,'GiftReceived',@Amount,'Transfer',@tid,@k2,0,@d2,NULL,NULL,@txn OUTPUT,@st OUTPUT;
  IF @st<>'OK' BEGIN ROLLBACK; THROW 50004, 'GiftReceived failed', 1; END

  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
  VALUES(@ToGuestId,'GiftReceived',CONCAT(N'קיבלת ',@Amount,N' נקודות במתנה'),
    CONCAT(CASE WHEN @Anonymous=1 THEN N'ממישהו מהמשפחה' ELSE CONCAT(N'מ',@fromName) END,
      CASE @msgSt WHEN 'Approved' THEN CONCAT(N': "',@Message,N'"') WHEN 'Pending' THEN N'. יש גם הקדשה, היא תופיע בקרוב' ELSE N'' END),
    N'/gift');
  COMMIT;
  SELECT 'OK' AS Status, CAST(0 AS BIT) AS Duplicate, @tid AS TransferId, @msgSt AS MessageStatus;
END
GO
/* 1) מתנות שקיבלתי (ההקדשה רק אחרי אישור, השם רק אם לא בעילום שם) 2) מתנות שנתתי */
CREATE OR ALTER PROC dbo.usp_GetMyGifts @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP 100 t.TransferId, t.Amount, CASE WHEN t.IsAnonymous=1 THEN NULL ELSE g.FullName END AS FromName,
    CASE WHEN t.MessageStatus='Approved' THEN t.Message END AS Message,
    CAST(CASE WHEN t.MessageStatus='Pending' THEN 1 ELSE 0 END AS BIT) AS MessagePending, t.CreatedAt
  FROM dbo.PointTransfers t JOIN dbo.Guests g ON g.GuestId=t.FromGuestId
  WHERE t.ToGuestId=@GuestId ORDER BY t.TransferId DESC;
  SELECT TOP 100 t.TransferId, t.Amount, g.FullName AS ToName, t.Message, t.MessageStatus, t.IsAnonymous, t.CreatedAt
  FROM dbo.PointTransfers t JOIN dbo.Guests g ON g.GuestId=t.ToGuestId
  WHERE t.FromGuestId=@GuestId ORDER BY t.TransferId DESC;
END
GO
/* ===== מתנות: מנהל (אישור הקדשות) ===== */
CREATE OR ALTER PROC dbo.usp_AdminGiftMessages @Status VARCHAR(10)='Pending' AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP 300 t.TransferId, t.Amount, t.Message, t.MessageStatus, t.IsAnonymous, t.CreatedAt, t.ReviewedBy, t.ReviewedAt,
    gf.FullName AS FromName, gt.FullName AS ToName, gf.IsTest
  FROM dbo.PointTransfers t JOIN dbo.Guests gf ON gf.GuestId=t.FromGuestId JOIN dbo.Guests gt ON gt.GuestId=t.ToGuestId
  WHERE t.MessageStatus=ISNULL(@Status,t.MessageStatus) AND t.MessageStatus<>'None'
  ORDER BY t.CreatedAt;
  SELECT COUNT(*) AS Pending FROM dbo.PointTransfers WHERE MessageStatus='Pending';
END
GO
/* @Approve=1: ההקדשה נחשפת למקבל (והוא מקבל התראה). 0: מוסתרת (הנקודות נשארות). Status: OK | NotFound | NotPending */
CREATE OR ALTER PROC dbo.usp_AdminGiftMessageDecide @TransferId INT, @Approve BIT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  BEGIN TRAN;
  DECLARE @st VARCHAR(10), @to INT, @anon BIT, @msg NVARCHAR(300), @from NVARCHAR(100);
  SELECT @st=t.MessageStatus, @to=t.ToGuestId, @anon=t.IsAnonymous, @msg=t.Message, @from=g.FullName
  FROM dbo.PointTransfers t WITH (UPDLOCK,ROWLOCK) JOIN dbo.Guests g ON g.GuestId=t.FromGuestId WHERE t.TransferId=@TransferId;
  IF @st IS NULL BEGIN ROLLBACK; SELECT 'NotFound' AS Status, CAST(NULL AS INT) AS GuestId; RETURN; END
  IF @st<>'Pending' BEGIN ROLLBACK; SELECT 'NotPending' AS Status, CAST(NULL AS INT) AS GuestId; RETURN; END
  UPDATE dbo.PointTransfers SET MessageStatus=CASE WHEN @Approve=1 THEN 'Approved' ELSE 'Hidden' END, ReviewedBy=@Admin, ReviewedAt=SYSUTCDATETIME()
  WHERE TransferId=@TransferId;
  IF @Approve=1
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    VALUES(@to,'GiftMessage',CASE WHEN @anon=1 THEN N'הקדשה בשבילך' ELSE CONCAT(N'הקדשה מ',@from) END,@msg,N'/gift');
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES(CASE WHEN @Approve=1 THEN 'ApproveGiftMessage' ELSE 'HideGiftMessage' END,CONCAT(N'TransferId=',@TransferId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, @to AS GuestId;
END
GO

/* ===== משימת בזק: הפעלה עכשיו לכמה דקות ===== */
CREATE OR ALTER PROC dbo.usp_AdminLaunchFlash @MissionId INT, @Minutes INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF @Minutes IS NULL OR @Minutes<1 OR @Minutes>240 BEGIN SELECT 'BadValue' AS Status; RETURN; END
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @title NVARCHAR(120), @pts INT;
  BEGIN TRAN;
  SELECT @title=Title, @pts=dbo.fn_MissionPoints(Points,Multiplier) FROM dbo.Missions WITH (UPDLOCK) WHERE MissionId=@MissionId AND Kind='Flash';
  IF @title IS NULL BEGIN ROLLBACK; SELECT 'NotFound' AS Status; RETURN; END
  UPDATE dbo.Missions SET IsActive=1, OpensAt=@now, ClosesAt=DATEADD(MINUTE,@Minutes,@now), UpdatedAt=@now WHERE MissionId=@MissionId;
  -- התראה רק למי שבקהל היעד
  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    SELECT g.GuestId,'Flash',N'משימת בזק!',CONCAT(@title,N' · ',@pts,N' נקודות · ',@Minutes,N' דקות'),CONCAT(N'/missions/',@MissionId)
    FROM dbo.Guests g WHERE g.IsActive=1 AND EXISTS(SELECT 1 FROM dbo.fn_GuestMissions(g.GuestId) m WHERE m.MissionId=@MissionId);
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('LaunchFlash',CONCAT(N'MissionId=',@MissionId,N' Minutes=',@Minutes),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, DATEADD(MINUTE,@Minutes,@now) AS ClosesAt;
END
GO
/* משימות בזק פעילות עכשיו (למסך באולם) */
CREATE OR ALTER PROC dbo.usp_GetActiveFlash AS
BEGIN
  SET NOCOUNT ON;
  SELECT MissionId, Title, dbo.fn_MissionPoints(Points,Multiplier) AS Points, Multiplier, ClosesAt
  FROM dbo.Missions
  WHERE Kind='Flash' AND IsActive=1 AND dbo.fn_FlagOn('FlashEnabled')=1
    AND OpensAt<=SYSUTCDATETIME() AND ClosesAt>SYSUTCDATETIME()
  ORDER BY ClosesAt;
END
GO

/* ===== קיר תוכן למסך באולם: רק הגשות שאושרו ופורסמו ל־Screen (הבדיקה כאן, לא בלקוח) ===== */
CREATE OR ALTER PROC dbo.usp_GetScreenWall AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP 60 s.SubmissionId, g.FullName AS GuestName, f.Name AS FamilyName, m.Title AS MissionTitle, m.InputType,
    s.PayloadText, s.MediaKind, s.PublishedAt
  FROM dbo.MissionSubmissions s
  JOIN dbo.Missions m ON m.MissionId=s.MissionId
  JOIN dbo.Guests g ON g.GuestId=s.GuestId JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  WHERE s.Status='Approved' AND s.Visibility='Screen' AND s.PublishedAt<=SYSUTCDATETIME()
    AND EXISTS(SELECT 1 FROM dbo.ContentPublications p WHERE p.SubmissionId=s.SubmissionId AND p.Target='Screen' AND p.UnpublishedAt IS NULL)
    AND (s.MediaKind IS NULL OR s.MediaKind='image')
  ORDER BY s.PublishedAt DESC;
END
GO

/* ===== מוגדרות מחדש (במקור ב־023): משימות בזק (Kind='Flash') ודגלים של שלב ב׳ ===== */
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
  WHERE (m.Kind IN ('Manual','Auto') OR (m.Kind='Flash' AND dbo.fn_FlagOn('FlashEnabled')=1))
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
  IF @kind NOT IN ('Manual','Flash') OR (@kind='Flash' AND dbo.fn_FlagOn('FlashEnabled')=0) BEGIN ROLLBACK; SELECT 'NotManual' AS Status; RETURN; END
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
    WHEN @kind='Auto' AND ISNULL(@event,'') NOT IN ('GameStarted','GameFinished') THEN 'autoEvent'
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
CREATE OR ALTER PROC dbo.usp_GetPointsConfig AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @p BIT=dbo.fn_FlagOn('PointsEnabled');
  SELECT @p AS PointsEnabled,
    CAST(@p & dbo.fn_FlagOn('MissionsEnabled') AS BIT) AS MissionsEnabled,
    CAST(@p & dbo.fn_FlagOn('PointsLeaderboardEnabled') AS BIT) AS LeaderboardEnabled,
    CAST(@p & dbo.fn_FlagOn('RewardsEnabled') AS BIT) AS RewardsEnabled,
    CAST(@p & dbo.fn_FlagOn('GiftsEnabled') AS BIT) AS GiftsEnabled,
    CAST(@p & dbo.fn_FlagOn('GoalEnabled') AS BIT) AS GoalEnabled,
    CAST(@p & dbo.fn_FlagOn('MissionsEnabled') & dbo.fn_FlagOn('FlashEnabled') AS BIT) AS FlashEnabled,
    ISNULL(dbo.fn_Setting('PointsCurrencyName'),N'נקודות טובות') AS CurrencyName,
    dbo.fn_PointsPaused() AS Paused,
    ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GiftMin')),1) AS GiftMin,
    ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('GiftMax')),500) AS GiftMax,
    dbo.fn_FlagOn('GiftAllowAnonymous') AS GiftAllowAnonymous;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminGetPointsSettings AS
BEGIN
  SET NOCOUNT ON;
  SELECT SettingKey, SettingValue FROM dbo.Settings
  WHERE SettingKey IN ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','PointsCurrencyName','AdminLockMinutes','MissionMaxTextLength','PointsPausedWindows',
    'RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled','GiftMin','GiftMax','GiftDailyLimit','GiftAllowAnonymous','GiftRequireApproval');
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
    ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','PointsCurrencyName','AdminLockMinutes','MissionMaxTextLength','PointsPausedWindows',
     'RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled','GiftMin','GiftMax','GiftDailyLimit','GiftAllowAnonymous','GiftRequireApproval'));
  IF @bad IS NOT NULL BEGIN SELECT 'BadKey' AS Status, @bad AS Field; RETURN; END
  SELECT TOP 1 @bad=k FROM @s WHERE
       (k IN ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled',
              'GiftAllowAnonymous','GiftRequireApproval') AND ISNULL(v,'') NOT IN (N'0',N'1'))
    OR (k='PointsCurrencyName' AND (v IS NULL OR LEN(v)>30))
    OR (k='AdminLockMinutes' AND (TRY_CONVERT(INT,v) IS NULL OR TRY_CONVERT(INT,v) NOT BETWEEN 1 AND 60))
    OR (k='MissionMaxTextLength' AND (TRY_CONVERT(INT,v) IS NULL OR TRY_CONVERT(INT,v) NOT BETWEEN 50 AND 2000))
    OR (k IN ('GiftMin','GiftMax') AND (TRY_CONVERT(INT,v) IS NULL OR TRY_CONVERT(INT,v) NOT BETWEEN 1 AND 100000))
    OR (k='GiftDailyLimit' AND (TRY_CONVERT(INT,v) IS NULL OR TRY_CONVERT(INT,v) NOT BETWEEN 1 AND 100))
    OR (k='PointsPausedWindows' AND v IS NOT NULL AND (LEN(v)>400 OR ISJSON(v)<>1 OR LEFT(v,1)<>N'['
        OR EXISTS(SELECT 1 FROM OPENJSON(CASE WHEN ISJSON(v)=1 THEN v END) WITH(f NVARCHAR(40) '$.from', t NVARCHAR(40) '$.to') w
                  WHERE dbo.fn_UtcFromIso(w.f) IS NULL OR dbo.fn_UtcFromIso(w.t) IS NULL OR dbo.fn_UtcFromIso(w.t)<=dbo.fn_UtcFromIso(w.f))));
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field; RETURN; END
  BEGIN TRAN;
  UPDATE t SET SettingValue=s.v FROM dbo.Settings t JOIN @s s ON s.k=t.SettingKey;
  -- מינימום לא גדול ממקסימום אחרי השמירה
  IF TRY_CONVERT(INT,dbo.fn_Setting('GiftMin')) > TRY_CONVERT(INT,dbo.fn_Setting('GiftMax'))
  BEGIN ROLLBACK; SELECT 'BadValue' AS Status, CAST('GiftMin' AS VARCHAR(50)) AS Field; RETURN; END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SavePointsSettings',LEFT(@Json,400),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field;
END
GO

/* ===== איפוס נתוני בדיקה (מוגדר מחדש: גם מימושים, מתנות) ===== */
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
  -- שלב ב׳: מימושים (שריון משתחרר יחד עם הארנק) ומתנות שבהן משתתף בדיקה (משני הצדדים)
  UPDATE r SET Stock=r.Stock+x.n FROM dbo.Rewards r
    JOIN (SELECT RewardId, COUNT(*) AS n FROM dbo.RewardRedemptions WHERE GuestId IN (SELECT GuestId FROM @t) AND Status<>'Rejected' GROUP BY RewardId) x
    ON x.RewardId=r.RewardId WHERE r.Stock IS NOT NULL;
  DELETE dbo.RewardRedemptions WHERE GuestId IN (SELECT GuestId FROM @t);
  -- מתנה בין משתמש בדיקה למוזמן אמיתי נשארת: היומן של המוזמן האמיתי נשען עליה
  DELETE dbo.PointTransfers WHERE FromGuestId IN (SELECT GuestId FROM @t) AND ToGuestId IN (SELECT GuestId FROM @t);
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
