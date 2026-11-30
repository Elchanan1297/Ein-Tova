-- עין טובה: נקודות, שלב ג׳. מכירה פומבית (שריון למוביל, Anti-sniping, סגירה פעם אחת), הגרלות (ההגרלה עצמה
-- בשרת עם RandomNumberGenerator, נרשמת פעם אחת ולא משתנה), ותיבות הפתעה בחנות. להריץ אחרי 024. בטוח להריץ שוב.
-- תוספתי: טבלאות חדשות, עמודות חדשות ב־Rewards / RewardRedemptions, שורות Settings (כל הדגלים כבויים).
-- מוגדרות כאן מחדש (במקור ב־024): usp_GetRewards, usp_GetMyRedemptions, usp_RedeemReward, usp_AdminSaveReward,
-- usp_GetPointsConfig, usp_AdminGetPointsSettings, usp_AdminSavePointsSettings, usp_AdminResetTestData. שינוי בהן מעכשיו רק כאן.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO

/* ===== מכירה פומבית: אחת פתוחה בכל רגע ===== */
IF OBJECT_ID('dbo.Auctions') IS NULL
CREATE TABLE dbo.Auctions(
  AuctionId INT IDENTITY PRIMARY KEY,
  Title NVARCHAR(120) NOT NULL,
  Description NVARCHAR(1000) NULL,
  ImageUrl NVARCHAR(300) NULL,
  StartPrice INT NOT NULL,
  Step INT NOT NULL,
  DurationSec INT NOT NULL,                 -- כמה זמן היא פתוחה מרגע הפתיחה
  Status VARCHAR(10) NOT NULL DEFAULT 'Draft',  -- Draft | Open | Closed | Cancelled
  OpenedAt DATETIME2 NULL,
  EndsAt DATETIME2 NULL,
  LeaderGuestId INT NULL REFERENCES dbo.Guests(GuestId),
  LeaderBid INT NULL,                       -- סכום השריון אצל המוביל
  WinnerGuestId INT NULL REFERENCES dbo.Guests(GuestId),
  FinalPrice INT NULL,
  ClosedAt DATETIME2 NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_Auctions_Status CHECK (Status IN ('Draft','Open','Closed','Cancelled')),
  CONSTRAINT CK_Auctions_Prices CHECK (StartPrice > 0 AND Step > 0 AND DurationSec BETWEEN 30 AND 7200));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_Auctions_OneOpen')
  CREATE UNIQUE INDEX UX_Auctions_OneOpen ON dbo.Auctions(Status) WHERE Status='Open';
GO
IF OBJECT_ID('dbo.AuctionBids') IS NULL
CREATE TABLE dbo.AuctionBids(
  BidId INT IDENTITY PRIMARY KEY,
  AuctionId INT NOT NULL REFERENCES dbo.Auctions(AuctionId),
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  Amount INT NOT NULL,
  IdempotencyKey VARCHAR(100) NOT NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME());
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_AuctionBids_Key')
  CREATE UNIQUE INDEX UX_AuctionBids_Key ON dbo.AuctionBids(GuestId, IdempotencyKey);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_AuctionBids_Auction')
  CREATE INDEX IX_AuctionBids_Auction ON dbo.AuctionBids(AuctionId, BidId DESC);
GO

/* ===== הגרלות ===== */
IF OBJECT_ID('dbo.Raffles') IS NULL
CREATE TABLE dbo.Raffles(
  RaffleId INT IDENTITY PRIMARY KEY,
  Title NVARCHAR(120) NOT NULL,
  Description NVARCHAR(1000) NULL,
  ImageUrl NVARCHAR(300) NULL,
  TicketPrice INT NOT NULL,
  MaxTicketsPerGuest INT NOT NULL DEFAULT 5,
  WinnersCount INT NOT NULL DEFAULT 1,
  ClosesAt DATETIME2 NULL,                  -- NULL = עד שהמנהל מגריל
  Status VARCHAR(10) NOT NULL DEFAULT 'Draft',  -- Draft | Open | Drawn | Cancelled
  DrawnAt DATETIME2 NULL,
  DrawnBy NVARCHAR(50) NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_Raffles_Status CHECK (Status IN ('Draft','Open','Drawn','Cancelled')),
  CONSTRAINT CK_Raffles_Values CHECK (TicketPrice > 0 AND MaxTicketsPerGuest BETWEEN 1 AND 100 AND WinnersCount BETWEEN 1 AND 20));
GO
IF OBJECT_ID('dbo.RaffleTickets') IS NULL
CREATE TABLE dbo.RaffleTickets(
  PurchaseId INT IDENTITY PRIMARY KEY,
  RaffleId INT NOT NULL REFERENCES dbo.Raffles(RaffleId),
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  Tickets INT NOT NULL,
  Price INT NOT NULL,
  IdempotencyKey VARCHAR(100) NOT NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_RaffleTickets_Tickets CHECK (Tickets > 0));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_RaffleTickets_Key')
  CREATE UNIQUE INDEX UX_RaffleTickets_Key ON dbo.RaffleTickets(GuestId, IdempotencyKey);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_RaffleTickets_Raffle')
  CREATE INDEX IX_RaffleTickets_Raffle ON dbo.RaffleTickets(RaffleId, GuestId);
GO
-- התוצאה: נרשמת פעם אחת (Status=Drawn), ולא משתנה. זוכה אחד לא זוכה פעמיים באותה הגרלה
IF OBJECT_ID('dbo.RaffleDraws') IS NULL
CREATE TABLE dbo.RaffleDraws(
  DrawId INT IDENTITY PRIMARY KEY,
  RaffleId INT NOT NULL REFERENCES dbo.Raffles(RaffleId),
  Position INT NOT NULL,
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  DrawnAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME());
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_RaffleDraws_Position')
  CREATE UNIQUE INDEX UX_RaffleDraws_Position ON dbo.RaffleDraws(RaffleId, Position);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_RaffleDraws_Guest')
  CREATE UNIQUE INDEX UX_RaffleDraws_Guest ON dbo.RaffleDraws(RaffleId, GuestId);
GO

/* ===== תיבות הפתעה: תגמול שבקנייה חושף תוכן (הודעה / תמונה), עם משקלות ===== */
IF COL_LENGTH('dbo.Rewards','SurpriseJson') IS NULL
  ALTER TABLE dbo.Rewards ADD SurpriseJson NVARCHAR(MAX) NULL;   -- [{"text":"...","imageUrl":null,"weight":1}]
IF COL_LENGTH('dbo.RewardRedemptions','RevealText') IS NULL
  ALTER TABLE dbo.RewardRedemptions ADD RevealText NVARCHAR(500) NULL, RevealImageUrl NVARCHAR(300) NULL;
GO

MERGE dbo.Settings AS t USING (VALUES
  ('AuctionsEnabled',N'0',N'שלב ג׳: מכירה פומבית'),
  ('RafflesEnabled',N'0',N'שלב ג׳: הגרלות'),
  ('AuctionSnipeSec',N'15',N'הצעה בשניות האחרונות האלה מאריכה את המכירה'),
  ('AuctionExtendSec',N'30',N'בכמה שניות להאריך')
) AS s(k,v,n) ON t.SettingKey=s.k
WHEN NOT MATCHED THEN INSERT(SettingKey,SettingValue,Note) VALUES(s.k,s.v,s.n);
GO

/* ===== מכירה פומבית: מוזמן ===== */
/* המכירה הפתוחה (או האחרונה שנסגרה), עם ההצעה הבאה המינימלית והאם אני מוביל/זוכה */
CREATE OR ALTER PROC dbo.usp_GetCurrentAuction @GuestId INT=NULL AS
BEGIN
  SET NOCOUNT ON;
  SELECT TOP 1 a.AuctionId, a.Title, a.Description, a.ImageUrl, a.StartPrice, a.Step, a.Status, a.EndsAt, a.LeaderBid,
    lg.FullName AS LeaderName, wg.FullName AS WinnerName, a.FinalPrice, a.ClosedAt,
    CASE WHEN a.LeaderBid IS NULL THEN a.StartPrice ELSE a.LeaderBid+a.Step END AS MinNext,
    CAST(CASE WHEN a.LeaderGuestId=@GuestId THEN 1 ELSE 0 END AS BIT) AS IAmLeader,
    CAST(CASE WHEN a.WinnerGuestId=@GuestId THEN 1 ELSE 0 END AS BIT) AS IAmWinner,
    (SELECT COUNT(*) FROM dbo.AuctionBids b WHERE b.AuctionId=a.AuctionId) AS Bids,
    SYSUTCDATETIME() AS ServerNow
  FROM dbo.Auctions a
  LEFT JOIN dbo.Guests lg ON lg.GuestId=a.LeaderGuestId
  LEFT JOIN dbo.Guests wg ON wg.GuestId=a.WinnerGuestId
  WHERE a.Status='Open' OR (a.Status='Closed' AND a.ClosedAt > DATEADD(HOUR,-2,SYSUTCDATETIME()))
  ORDER BY CASE WHEN a.Status='Open' THEN 0 ELSE 1 END, a.ClosedAt DESC;
END
GO
/* הצעה: שריון אצל המציע החדש, שחרור אצל המוביל הקודם, באותה טרנזקציה (ארנקים לפי GuestId עולה).
   הצעה בשניות האחרונות מאריכה (Anti-sniping).
   Status: OK | Disabled | Paused | NotOpen | Ended | TooLow | Insufficient. אותו @Key = אותה הצעה */
CREATE OR ALTER PROC dbo.usp_PlaceBid @GuestId INT, @AuctionId INT, @Amount INT, @Key VARCHAR(100) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @st VARCHAR(20), @x INT;
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('AuctionsEnabled')=0 BEGIN SELECT 'Disabled' AS Status; RETURN; END
  IF dbo.fn_PointsPaused()=1 BEGIN SELECT 'Paused' AS Status; RETURN; END
  IF NOT EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@GuestId AND IsActive=1) BEGIN SELECT 'NotOpen' AS Status; RETURN; END

  BEGIN TRAN;
  DECLARE @status VARCHAR(10), @ends DATETIME2, @leader INT, @lead INT, @start INT, @step INT;
  SELECT @status=Status, @ends=EndsAt, @leader=LeaderGuestId, @lead=LeaderBid, @start=StartPrice, @step=Step
  FROM dbo.Auctions WITH (UPDLOCK,ROWLOCK) WHERE AuctionId=@AuctionId;

  IF EXISTS(SELECT 1 FROM dbo.AuctionBids WHERE GuestId=@GuestId AND IdempotencyKey=@Key)
  BEGIN
    COMMIT; SELECT 'OK' AS Status, CAST(1 AS BIT) AS Duplicate, @ends AS EndsAt; RETURN;
  END
  IF @status IS NULL OR @status<>'Open' BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
  IF @ends <= @now BEGIN ROLLBACK; SELECT 'Ended' AS Status; RETURN; END
  DECLARE @min INT=CASE WHEN @lead IS NULL THEN @start ELSE @lead+@step END;
  IF @Amount IS NULL OR @Amount < @min BEGIN ROLLBACK; SELECT 'TooLow' AS Status, @min AS MinNext; RETURN; END

  -- נעילת הארנקים בסדר קבוע
  DECLARE @lo INT=CASE WHEN @leader IS NULL OR @GuestId<@leader THEN @GuestId ELSE @leader END,
          @hi INT=CASE WHEN @leader IS NULL OR @leader=@GuestId THEN NULL WHEN @GuestId<@leader THEN @leader ELSE @GuestId END;
  IF NOT EXISTS(SELECT 1 FROM dbo.PointWallets WITH (UPDLOCK,HOLDLOCK) WHERE GuestId=@lo) INSERT dbo.PointWallets(GuestId) VALUES(@lo);
  SELECT @x=Balance FROM dbo.PointWallets WITH (UPDLOCK,ROWLOCK) WHERE GuestId=@lo;
  IF @hi IS NOT NULL
  BEGIN
    IF NOT EXISTS(SELECT 1 FROM dbo.PointWallets WITH (UPDLOCK,HOLDLOCK) WHERE GuestId=@hi) INSERT dbo.PointWallets(GuestId) VALUES(@hi);
    SELECT @x=Balance FROM dbo.PointWallets WITH (UPDLOCK,ROWLOCK) WHERE GuestId=@hi;
  END

  -- שחרור השריון של המוביל הקודם (גם אם זה אותו מציע שמעלה), ואז שריון ההצעה החדשה
  IF @leader IS NOT NULL
  BEGIN
    DECLARE @rel INT=-@lead;
    EXEC dbo.usp_PointsHold @leader,@rel,@st OUTPUT;
    IF @st<>'OK' BEGIN ROLLBACK; THROW 50005, 'Auction hold release failed', 1; END
  END
  EXEC dbo.usp_PointsHold @GuestId,@Amount,@st OUTPUT;
  IF @st<>'OK' BEGIN ROLLBACK; SELECT 'Insufficient' AS Status; RETURN; END

  DECLARE @snipe INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('AuctionSnipeSec')),15), @ext INT=ISNULL(TRY_CONVERT(INT,dbo.fn_Setting('AuctionExtendSec')),30);
  DECLARE @newEnds DATETIME2=CASE WHEN DATEDIFF_BIG(MILLISECOND,@now,@ends) <= @snipe*1000 THEN DATEADD(SECOND,@ext,@ends) ELSE @ends END;
  UPDATE dbo.Auctions SET LeaderGuestId=@GuestId, LeaderBid=@Amount, EndsAt=@newEnds WHERE AuctionId=@AuctionId;
  INSERT dbo.AuctionBids(AuctionId,GuestId,Amount,IdempotencyKey) VALUES(@AuctionId,@GuestId,@Amount,@Key);
  IF @leader IS NOT NULL AND @leader<>@GuestId
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    VALUES(@leader,'Outbid',N'מישהו עקף אותך במכירה',CONCAT(N'ההצעה עכשיו ',@Amount,N'. הנקודות ששמרת חזרו אליך.'),N'/auction');
  COMMIT;
  SELECT 'OK' AS Status, CAST(0 AS BIT) AS Duplicate, @newEnds AS EndsAt, @leader AS PrevLeader;
END
GO
/* סגירה: מחייב רק את הזוכה (AuctionWin מהשריון). פעם אחת: סגירה שנייה מחזירה את אותה תוצאה.
   @Force=1 (מנהל): סוגר עכשיו גם לפני הזמן. Status: OK | NotOpen | NotDue */
CREATE OR ALTER PROC dbo.usp_CloseAuction @AuctionId INT, @Force BIT=0, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @st VARCHAR(20), @txn INT;
  BEGIN TRAN;
  DECLARE @status VARCHAR(10), @ends DATETIME2, @leader INT, @lead INT, @title NVARCHAR(120);
  SELECT @status=Status, @ends=EndsAt, @leader=LeaderGuestId, @lead=LeaderBid, @title=Title
  FROM dbo.Auctions WITH (UPDLOCK,ROWLOCK) WHERE AuctionId=@AuctionId;
  IF @status='Closed'
  BEGIN
    COMMIT;
    SELECT 'OK' AS Status, CAST(1 AS BIT) AS AlreadyClosed, WinnerGuestId, FinalPrice FROM dbo.Auctions WHERE AuctionId=@AuctionId;
    RETURN;
  END
  IF @status IS NULL OR @status<>'Open' BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
  IF @ends > @now AND @Force=0 BEGIN ROLLBACK; SELECT 'NotDue' AS Status; RETURN; END

  IF @leader IS NOT NULL
  BEGIN
    DECLARE @rel INT=-@lead, @neg INT=-@lead, @k VARCHAR(100)=CONCAT('auction:',@AuctionId,':win'), @d NVARCHAR(300)=CONCAT(N'זכייה במכירה: ',@title);
    EXEC dbo.usp_PointsHold @leader,@rel,@st OUTPUT;
    IF @st='OK' EXEC dbo.usp_PointsPost @leader,'AuctionWin',@neg,'Auction',@AuctionId,@k,0,@d,@Admin,NULL,@txn OUTPUT,@st OUTPUT;
    IF @st NOT IN ('OK','Duplicate') BEGIN ROLLBACK; THROW 50006, 'Auction charge failed', 1; END
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    VALUES(@leader,'AuctionWin',N'זכית במכירה!',CONCAT(N'"',@title,N'" שלך, ב־',@lead,N' נקודות'),N'/auction');
  END
  UPDATE dbo.Auctions SET Status='Closed', WinnerGuestId=@leader, FinalPrice=@lead, ClosedAt=@now, EndsAt=CASE WHEN EndsAt>@now THEN @now ELSE EndsAt END
  WHERE AuctionId=@AuctionId;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('CloseAuction',CONCAT(N'AuctionId=',@AuctionId,N' Winner=',@leader,N' Price=',@lead),ISNULL(@Admin,N'שרת'));
  COMMIT;
  SELECT 'OK' AS Status, CAST(0 AS BIT) AS AlreadyClosed, @leader AS WinnerGuestId, @lead AS FinalPrice;
END
GO
/* למשימת הרקע: מכירות שהזמן שלהן נגמר */
CREATE OR ALTER PROC dbo.usp_AuctionsDue AS
BEGIN
  SET NOCOUNT ON;
  SELECT AuctionId FROM dbo.Auctions WHERE Status='Open' AND EndsAt<=SYSUTCDATETIME();
END
GO

/* ===== מכירה פומבית: מנהל ===== */
CREATE OR ALTER PROC dbo.usp_AdminListAuctions AS
BEGIN
  SET NOCOUNT ON;
  SELECT a.*, lg.FullName AS LeaderName, wg.FullName AS WinnerName,
    (SELECT COUNT(*) FROM dbo.AuctionBids b WHERE b.AuctionId=a.AuctionId) AS Bids
  FROM dbo.Auctions a LEFT JOIN dbo.Guests lg ON lg.GuestId=a.LeaderGuestId LEFT JOIN dbo.Guests wg ON wg.GuestId=a.WinnerGuestId
  ORDER BY CASE a.Status WHEN 'Open' THEN 0 WHEN 'Draft' THEN 1 ELSE 2 END, a.AuctionId DESC;
END
GO
/* @Json: {"auctionId":null|n,"title":"...","description":"...","imageUrl":null,"startPrice":100,"step":20,"durationSec":300}. רק טיוטה נערכת */
CREATE OR ALTER PROC dbo.usp_AdminSaveAuction @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, 'json' AS Field, CAST(NULL AS INT) AS AuctionId; RETURN; END
  DECLARE @id INT, @title NVARCHAR(200), @desc NVARCHAR(MAX), @img NVARCHAR(300), @start INT, @step INT, @dur INT;
  SELECT @id=auctionId, @title=NULLIF(LTRIM(RTRIM(title)),N''), @desc=NULLIF(LTRIM(RTRIM(description)),N''), @img=NULLIF(imageUrl,N''),
    @start=startPrice, @step=step, @dur=durationSec
  FROM OPENJSON(@Json) WITH(auctionId INT, title NVARCHAR(200), description NVARCHAR(MAX), imageUrl NVARCHAR(300), startPrice INT, step INT, durationSec INT);
  DECLARE @bad VARCHAR(30)=CASE
    WHEN @title IS NULL OR LEN(@title)>120 THEN 'title'
    WHEN LEN(ISNULL(@desc,N''))>1000 THEN 'description'
    WHEN @start IS NULL OR @start<1 OR @start>1000000 THEN 'startPrice'
    WHEN @step IS NULL OR @step<1 OR @step>100000 THEN 'step'
    WHEN @dur IS NULL OR @dur NOT BETWEEN 30 AND 7200 THEN 'durationSec'
    WHEN @img IS NOT NULL AND @img NOT LIKE N'/media/%' THEN 'imageUrl'
    ELSE NULL END;
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field, @id AS AuctionId; RETURN; END
  BEGIN TRAN;
  IF @id IS NULL
  BEGIN
    INSERT dbo.Auctions(Title,Description,ImageUrl,StartPrice,Step,DurationSec) VALUES(@title,@desc,@img,@start,@step,@dur);
    SET @id=SCOPE_IDENTITY();
  END
  ELSE
  BEGIN
    UPDATE dbo.Auctions SET Title=@title, Description=@desc, ImageUrl=@img, StartPrice=@start, Step=@step, DurationSec=@dur
    WHERE AuctionId=@id AND Status='Draft';
    IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotDraft' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS AuctionId; RETURN; END
  END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SaveAuction',CONCAT(N'AuctionId=',@id),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS AuctionId;
END
GO
/* פתיחה (רק אחת פתוחה בכל רגע). Status: OK | NotDraft | AnotherOpen */
CREATE OR ALTER PROC dbo.usp_AdminOpenAuction @AuctionId INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @title NVARCHAR(120);
  BEGIN TRAN;
  IF EXISTS(SELECT 1 FROM dbo.Auctions WITH (UPDLOCK,HOLDLOCK) WHERE Status='Open') BEGIN ROLLBACK; SELECT 'AnotherOpen' AS Status; RETURN; END
  UPDATE dbo.Auctions SET Status='Open', OpenedAt=@now, EndsAt=DATEADD(SECOND,DurationSec,@now) WHERE AuctionId=@AuctionId AND Status='Draft';
  IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotDraft' AS Status; RETURN; END
  SET @title=(SELECT Title FROM dbo.Auctions WHERE AuctionId=@AuctionId);
  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    SELECT GuestId,'AuctionOpen',N'מכירה פומבית נפתחה!',@title,N'/auction' FROM dbo.Guests WHERE IsActive=1;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('OpenAuction',CONCAT(N'AuctionId=',@AuctionId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status;
END
GO
/* ביטול: משחרר את השריון של המוביל, בלי זוכה. Status: OK | NotOpen */
CREATE OR ALTER PROC dbo.usp_AdminCancelAuction @AuctionId INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @st VARCHAR(20), @leader INT, @lead INT, @status VARCHAR(10);
  BEGIN TRAN;
  SELECT @status=Status, @leader=LeaderGuestId, @lead=LeaderBid FROM dbo.Auctions WITH (UPDLOCK,ROWLOCK) WHERE AuctionId=@AuctionId;
  IF @status NOT IN ('Open','Draft') OR @status IS NULL BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
  IF @leader IS NOT NULL
  BEGIN
    DECLARE @rel INT=-@lead;
    EXEC dbo.usp_PointsHold @leader,@rel,@st OUTPUT;
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link) VALUES(@leader,'AuctionCancelled',N'המכירה בוטלה',N'הנקודות ששמרת חזרו אליך',N'/auction');
  END
  UPDATE dbo.Auctions SET Status='Cancelled', ClosedAt=SYSUTCDATETIME() WHERE AuctionId=@AuctionId;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('CancelAuction',CONCAT(N'AuctionId=',@AuctionId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status;
END
GO

/* ===== הגרלות: מוזמן ===== */
CREATE OR ALTER PROC dbo.usp_GetRaffles @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  SELECT r.RaffleId, r.Title, r.Description, r.ImageUrl, r.TicketPrice, r.MaxTicketsPerGuest, r.WinnersCount, r.ClosesAt, r.Status,
    ISNULL((SELECT SUM(t.Tickets) FROM dbo.RaffleTickets t WHERE t.RaffleId=r.RaffleId AND t.GuestId=@GuestId),0) AS MyTickets,
    ISNULL((SELECT SUM(t.Tickets) FROM dbo.RaffleTickets t WHERE t.RaffleId=r.RaffleId),0) AS TotalTickets,
    CAST(CASE WHEN r.Status='Open' AND (r.ClosesAt IS NULL OR r.ClosesAt>@now) THEN 1 ELSE 0 END AS BIT) AS CanBuy,
    (SELECT d.Position, g.FullName FROM dbo.RaffleDraws d JOIN dbo.Guests g ON g.GuestId=d.GuestId
     WHERE d.RaffleId=r.RaffleId ORDER BY d.Position FOR JSON PATH) AS WinnersJson,
    CAST(CASE WHEN EXISTS(SELECT 1 FROM dbo.RaffleDraws d WHERE d.RaffleId=r.RaffleId AND d.GuestId=@GuestId) THEN 1 ELSE 0 END AS BIT) AS IWon
  FROM dbo.Raffles r
  WHERE r.Status IN ('Open','Drawn')
  ORDER BY CASE r.Status WHEN 'Open' THEN 0 ELSE 1 END, r.RaffleId DESC;
END
GO
/* קניית כרטיסים. Status: OK | Disabled | Paused | Closed | LimitReached | Insufficient. אותו @Key = אותה קנייה */
CREATE OR ALTER PROC dbo.usp_BuyRaffleTickets @GuestId INT, @RaffleId INT, @Count INT, @Key VARCHAR(100) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME(), @st VARCHAR(20), @txn INT;
  IF dbo.fn_FlagOn('PointsEnabled')=0 OR dbo.fn_FlagOn('RafflesEnabled')=0 BEGIN SELECT 'Disabled' AS Status; RETURN; END
  IF dbo.fn_PointsPaused()=1 BEGIN SELECT 'Paused' AS Status; RETURN; END
  IF @Count IS NULL OR @Count<1 OR @Count>100 BEGIN SELECT 'LimitReached' AS Status; RETURN; END
  BEGIN TRAN;
  DECLARE @status VARCHAR(10), @closes DATETIME2, @price INT, @max INT, @title NVARCHAR(120);
  SELECT @status=Status, @closes=ClosesAt, @price=TicketPrice, @max=MaxTicketsPerGuest, @title=Title
  FROM dbo.Raffles WITH (UPDLOCK,ROWLOCK) WHERE RaffleId=@RaffleId;
  DECLARE @pid INT=(SELECT PurchaseId FROM dbo.RaffleTickets WHERE GuestId=@GuestId AND IdempotencyKey=@Key);
  IF @pid IS NOT NULL BEGIN COMMIT; SELECT 'OK' AS Status, CAST(1 AS BIT) AS Duplicate, @pid AS PurchaseId; RETURN; END
  IF @status IS NULL OR @status<>'Open' OR @closes<=@now BEGIN ROLLBACK; SELECT 'Closed' AS Status; RETURN; END
  IF ISNULL((SELECT SUM(Tickets) FROM dbo.RaffleTickets WHERE RaffleId=@RaffleId AND GuestId=@GuestId),0)+@Count > @max
    BEGIN ROLLBACK; SELECT 'LimitReached' AS Status, @max AS Max; RETURN; END
  INSERT dbo.RaffleTickets(RaffleId,GuestId,Tickets,Price,IdempotencyKey) VALUES(@RaffleId,@GuestId,@Count,@price*@Count,@Key);
  SET @pid=SCOPE_IDENTITY();
  DECLARE @neg INT=-(@price*@Count), @k VARCHAR(100)=CONCAT('raffle:',@pid), @d NVARCHAR(300)=CONCAT(@Count,N' כרטיסים: ',@title);
  EXEC dbo.usp_PointsPost @GuestId,'RaffleTicket',@neg,'Raffle',@RaffleId,@k,0,@d,NULL,NULL,@txn OUTPUT,@st OUTPUT;
  IF @st<>'OK' BEGIN ROLLBACK; SELECT 'Insufficient' AS Status; RETURN; END
  COMMIT;
  SELECT 'OK' AS Status, CAST(0 AS BIT) AS Duplicate, @pid AS PurchaseId;
END
GO

/* ===== הגרלות: מנהל ===== */
CREATE OR ALTER PROC dbo.usp_AdminListRaffles AS
BEGIN
  SET NOCOUNT ON;
  SELECT r.*, ISNULL((SELECT SUM(t.Tickets) FROM dbo.RaffleTickets t WHERE t.RaffleId=r.RaffleId),0) AS TotalTickets,
    (SELECT COUNT(DISTINCT t.GuestId) FROM dbo.RaffleTickets t WHERE t.RaffleId=r.RaffleId) AS Players,
    (SELECT d.Position, g.FullName FROM dbo.RaffleDraws d JOIN dbo.Guests g ON g.GuestId=d.GuestId
     WHERE d.RaffleId=r.RaffleId ORDER BY d.Position FOR JSON PATH) AS WinnersJson
  FROM dbo.Raffles r ORDER BY CASE r.Status WHEN 'Open' THEN 0 WHEN 'Draft' THEN 1 ELSE 2 END, r.RaffleId DESC;
END
GO
/* @Json: {"raffleId":null|n,"title":"...","description":"...","imageUrl":null,"ticketPrice":20,"maxTicketsPerGuest":5,"winnersCount":1,"closesAt":null}.
   רק טיוטה נערכת; "open":true פותחת */
CREATE OR ALTER PROC dbo.usp_AdminSaveRaffle @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, 'json' AS Field, CAST(NULL AS INT) AS RaffleId; RETURN; END
  DECLARE @id INT, @title NVARCHAR(200), @desc NVARCHAR(MAX), @img NVARCHAR(300), @price INT, @max INT, @win INT, @closesS NVARCHAR(40);
  SELECT @id=raffleId, @title=NULLIF(LTRIM(RTRIM(title)),N''), @desc=NULLIF(LTRIM(RTRIM(description)),N''), @img=NULLIF(imageUrl,N''),
    @price=ticketPrice, @max=ISNULL(maxTicketsPerGuest,5), @win=ISNULL(winnersCount,1), @closesS=closesAt
  FROM OPENJSON(@Json) WITH(raffleId INT, title NVARCHAR(200), description NVARCHAR(MAX), imageUrl NVARCHAR(300), ticketPrice INT,
    maxTicketsPerGuest INT, winnersCount INT, closesAt NVARCHAR(40));
  DECLARE @closes DATETIME2=dbo.fn_UtcFromIso(@closesS);
  DECLARE @bad VARCHAR(30)=CASE
    WHEN @title IS NULL OR LEN(@title)>120 THEN 'title'
    WHEN LEN(ISNULL(@desc,N''))>1000 THEN 'description'
    WHEN @price IS NULL OR @price<1 OR @price>100000 THEN 'ticketPrice'
    WHEN @max NOT BETWEEN 1 AND 100 THEN 'maxTicketsPerGuest'
    WHEN @win NOT BETWEEN 1 AND 20 THEN 'winnersCount'
    WHEN @closesS IS NOT NULL AND @closesS<>N'' AND @closes IS NULL THEN 'closesAt'
    WHEN @img IS NOT NULL AND @img NOT LIKE N'/media/%' THEN 'imageUrl'
    ELSE NULL END;
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field, @id AS RaffleId; RETURN; END
  BEGIN TRAN;
  IF @id IS NULL
  BEGIN
    INSERT dbo.Raffles(Title,Description,ImageUrl,TicketPrice,MaxTicketsPerGuest,WinnersCount,ClosesAt)
    VALUES(@title,@desc,@img,@price,@max,@win,@closes);
    SET @id=SCOPE_IDENTITY();
  END
  ELSE
  BEGIN
    UPDATE dbo.Raffles SET Title=@title, Description=@desc, ImageUrl=@img, TicketPrice=@price, MaxTicketsPerGuest=@max,
      WinnersCount=@win, ClosesAt=@closes WHERE RaffleId=@id AND Status='Draft';
    IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotDraft' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS RaffleId; RETURN; END
  END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SaveRaffle',CONCAT(N'RaffleId=',@id),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS RaffleId;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminOpenRaffle @RaffleId INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  BEGIN TRAN;
  UPDATE dbo.Raffles SET Status='Open' WHERE RaffleId=@RaffleId AND Status='Draft';
  IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotDraft' AS Status; RETURN; END
  INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
    SELECT GuestId,'RaffleOpen',N'הגרלה חדשה!',(SELECT Title FROM dbo.Raffles WHERE RaffleId=@RaffleId),N'/shop' FROM dbo.Guests WHERE IsActive=1;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('OpenRaffle',CONCAT(N'RaffleId=',@RaffleId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status;
END
GO
/* הכרטיסים להגרלה (השרת מגריל עם RandomNumberGenerator ומחזיר את התוצאה ל־usp_RecordRaffleDraw) */
CREATE OR ALTER PROC dbo.usp_GetRaffleEntries @RaffleId INT AS
BEGIN
  SET NOCOUNT ON;
  SELECT r.Status, r.WinnersCount FROM dbo.Raffles r WHERE r.RaffleId=@RaffleId;
  SELECT t.GuestId, SUM(t.Tickets) AS Tickets FROM dbo.RaffleTickets t JOIN dbo.Guests g ON g.GuestId=t.GuestId
  WHERE t.RaffleId=@RaffleId GROUP BY t.GuestId ORDER BY t.GuestId;
END
GO
/* רישום התוצאה, פעם אחת: אם כבר הוגרל, מחזיר את התוצאה הקיימת ולא משנה אותה.
   @Json: [guestId, guestId, ...] לפי סדר. Status: OK | NotOpen. AlreadyDrawn=1 = התוצאה הקודמת */
CREATE OR ALTER PROC dbo.usp_RecordRaffleDraw @RaffleId INT, @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  BEGIN TRAN;
  DECLARE @status VARCHAR(10)=(SELECT Status FROM dbo.Raffles WITH (UPDLOCK,ROWLOCK) WHERE RaffleId=@RaffleId), @already BIT=0;
  IF @status='Drawn' SET @already=1;
  ELSE IF @status<>'Open' OR @status IS NULL BEGIN ROLLBACK; SELECT 'NotOpen' AS Status, CAST(0 AS BIT) AS AlreadyDrawn; RETURN; END
  ELSE
  BEGIN
    INSERT dbo.RaffleDraws(RaffleId,Position,GuestId)
      SELECT @RaffleId, CAST([key] AS INT)+1, TRY_CONVERT(INT,[value]) FROM OPENJSON(@Json)
      WHERE TRY_CONVERT(INT,[value]) IN (SELECT GuestId FROM dbo.RaffleTickets WHERE RaffleId=@RaffleId);
    UPDATE dbo.Raffles SET Status='Drawn', DrawnAt=SYSUTCDATETIME(), DrawnBy=@Admin WHERE RaffleId=@RaffleId;
    INSERT dbo.Notifications(GuestId,Type,Title,Body,Link)
      SELECT d.GuestId,'RaffleWin',N'זכית בהגרלה!',r.Title,N'/shop' FROM dbo.RaffleDraws d JOIN dbo.Raffles r ON r.RaffleId=d.RaffleId WHERE d.RaffleId=@RaffleId;
    INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('DrawRaffle',LEFT(CONCAT(N'RaffleId=',@RaffleId,N' ',@Json),400),@Admin);
  END
  COMMIT;
  SELECT 'OK' AS Status, @already AS AlreadyDrawn;
  SELECT d.Position, d.GuestId, g.FullName, f.Name AS FamilyName, d.DrawnAt
  FROM dbo.RaffleDraws d JOIN dbo.Guests g ON g.GuestId=d.GuestId JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  WHERE d.RaffleId=@RaffleId ORDER BY d.Position;
END
GO
/* ביטול: כל הכרטיסים מוחזרים (Refund). Status: OK | NotOpen */
CREATE OR ALTER PROC dbo.usp_AdminCancelRaffle @RaffleId INT, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @status VARCHAR(10), @g INT, @price INT, @pid INT, @k VARCHAR(100), @st VARCHAR(20), @txn INT, @title NVARCHAR(120);
  BEGIN TRAN;
  SELECT @status=Status, @title=Title FROM dbo.Raffles WITH (UPDLOCK,ROWLOCK) WHERE RaffleId=@RaffleId;
  IF @status NOT IN ('Open','Draft') OR @status IS NULL BEGIN ROLLBACK; SELECT 'NotOpen' AS Status; RETURN; END
  DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT PurchaseId, GuestId, Price FROM dbo.RaffleTickets WHERE RaffleId=@RaffleId ORDER BY GuestId;
  OPEN c; FETCH NEXT FROM c INTO @pid, @g, @price;
  WHILE @@FETCH_STATUS=0
  BEGIN
    SET @k=CONCAT('raffle-refund:',@pid);
    DECLARE @d NVARCHAR(300)=CONCAT(N'החזר כרטיסים: ',@title);
    EXEC dbo.usp_PointsPost @g,'Refund',@price,'Raffle',@RaffleId,@k,0,@d,@Admin,NULL,@txn OUTPUT,@st OUTPUT;
    FETCH NEXT FROM c INTO @pid, @g, @price;
  END
  CLOSE c; DEALLOCATE c;
  UPDATE dbo.Raffles SET Status='Cancelled' WHERE RaffleId=@RaffleId;
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('CancelRaffle',CONCAT(N'RaffleId=',@RaffleId),@Admin);
  COMMIT;
  SELECT 'OK' AS Status;
END
GO

/* ===== אלבום ברכות לאבא: כל מה שאושר ופורסם ל־Album ===== */
CREATE OR ALTER PROC dbo.usp_AdminAlbumItems AS
BEGIN
  SET NOCOUNT ON;
  SELECT s.SubmissionId, g.FullName AS GuestName, f.Name AS FamilyName, m.Title AS MissionTitle, m.InputType,
    s.PayloadText, s.MediaKind, s.MediaKey, s.MediaType, s.CreatedAt, s.PublishedAt
  FROM dbo.MissionSubmissions s
  JOIN dbo.Missions m ON m.MissionId=s.MissionId
  JOIN dbo.Guests g ON g.GuestId=s.GuestId JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  WHERE s.Status='Approved' AND s.Visibility='Album' AND g.IsTest=0
    AND EXISTS(SELECT 1 FROM dbo.ContentPublications p WHERE p.SubmissionId=s.SubmissionId AND p.Target='Album' AND p.UnpublishedAt IS NULL)
  ORDER BY f.SortOrder, f.Name, g.FullName, s.CreatedAt;
END
GO

/* ===== מוגדרות מחדש (במקור ב־024): תיבות הפתעה בחנות, דגלים ואיפוס בדיקה של שלב ג׳ ===== */
CREATE OR ALTER PROC dbo.usp_GetRewards @GuestId INT AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  SELECT r.RewardId, r.Name, r.Description, r.ImageUrl, r.Price, r.Stock, r.MaxPerParticipant, r.AvailableFrom, r.AvailableTo,
    r.RequiresApproval, CAST(CASE WHEN r.SurpriseJson IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS IsSurprise, ISNULL(u.Mine,0) AS Mine,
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
  SELECT x.RedemptionId, x.RewardId, r.Name, x.Price, x.Status, x.Note, x.CreatedAt, x.DecidedAt, x.DeliveredAt,
    -- ההפתעה נחשפת רק אחרי שהמימוש אושר
    CASE WHEN x.Status IN ('Approved','Delivered') THEN x.RevealText END AS RevealText,
    CASE WHEN x.Status IN ('Approved','Delivered') THEN x.RevealImageUrl END AS RevealImageUrl
  FROM dbo.RewardRedemptions x JOIN dbo.Rewards r ON r.RewardId=x.RewardId
  WHERE x.GuestId=@GuestId ORDER BY x.RedemptionId DESC;
END
GO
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
    SELECT 'OK' AS Status, CAST(1 AS BIT) AS Duplicate, RedemptionId, Status AS RedemptionStatus, Price,
      CASE WHEN Status='Approved' THEN RevealText END AS RevealText, CASE WHEN Status='Approved' THEN RevealImageUrl END AS RevealImageUrl
    FROM dbo.RewardRedemptions WHERE RedemptionId=@rid;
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
  -- תיבת הפתעה: בחירה לפי משקלות, עם CRYPT_GEN_RANDOM (אקראיות קריפטוגרפית), ונשמרת עם המימוש
  DECLARE @sj NVARCHAR(MAX)=(SELECT SurpriseJson FROM dbo.Rewards WHERE RewardId=@RewardId);
  IF @sj IS NOT NULL AND ISJSON(@sj)=1
  BEGIN
    DECLARE @opts TABLE(i INT IDENTITY, t NVARCHAR(500), img NVARCHAR(300), w INT);
    INSERT @opts(t,img,w) SELECT [text], imageUrl, CASE WHEN weight>0 THEN weight ELSE 1 END
      FROM OPENJSON(@sj) WITH([text] NVARCHAR(500), imageUrl NVARCHAR(300), weight INT);
    DECLARE @tot BIGINT=(SELECT SUM(w) FROM @opts);
    IF @tot>0
    BEGIN
      DECLARE @pick BIGINT=CAST(CRYPT_GEN_RANDOM(4) AS BIGINT) % @tot;
      UPDATE dbo.RewardRedemptions SET RevealText=o.t, RevealImageUrl=o.img
      FROM (SELECT TOP 1 t, img FROM (SELECT t, img, SUM(w) OVER(ORDER BY i ROWS UNBOUNDED PRECEDING) AS cum FROM @opts) z
            WHERE cum > @pick ORDER BY cum) o
      WHERE RedemptionId=@rid;
    END
  END
  IF @appr=1
    EXEC dbo.usp_PointsHold @GuestId,@price,@st OUTPUT;
  ELSE
  BEGIN
    DECLARE @k VARCHAR(100)=CONCAT('redeem:',@rid), @neg INT=-@price;
    EXEC dbo.usp_PointsPost @GuestId,'RewardPurchase',@neg,'Redemption',@rid,@k,0,@name,NULL,NULL,@txn OUTPUT,@st OUTPUT;
  END
  IF @st<>'OK' BEGIN ROLLBACK; SELECT 'Insufficient' AS Status; RETURN; END
  COMMIT;
  SELECT 'OK' AS Status, CAST(0 AS BIT) AS Duplicate, RedemptionId, Status AS RedemptionStatus, Price,
    CASE WHEN Status='Approved' THEN RevealText END AS RevealText, CASE WHEN Status='Approved' THEN RevealImageUrl END AS RevealImageUrl
  FROM dbo.RewardRedemptions WHERE RedemptionId=@rid;
END
GO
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
  -- תיבת הפתעה: [{"text":"...","imageUrl":null,"weight":1}] (או null = תגמול רגיל)
  DECLARE @surprise NVARCHAR(MAX)=JSON_QUERY(@Json,'$.surprise');
  IF @surprise IS NOT NULL AND NOT EXISTS(SELECT 1 FROM OPENJSON(@surprise)) SET @surprise=NULL;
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
    WHEN @surprise IS NOT NULL AND (LEFT(@surprise,1)<>N'['
      OR EXISTS(SELECT 1 FROM OPENJSON(@surprise) WITH([text] NVARCHAR(600), imageUrl NVARCHAR(400), weight INT) o
                WHERE LEN(LTRIM(RTRIM(ISNULL(o.[text],N''))))=0 OR LEN(o.[text])>500 OR (o.imageUrl IS NOT NULL AND o.imageUrl NOT LIKE N'/media/%')
                   OR ISNULL(o.weight,1)<1 OR ISNULL(o.weight,1)>1000)) THEN 'surprise'
    ELSE NULL END;
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field, @id AS RewardId; RETURN; END
  BEGIN TRAN;
  IF @id IS NULL
  BEGIN
    INSERT dbo.Rewards(Name,Description,ImageUrl,Price,Stock,MaxPerParticipant,AvailableFrom,AvailableTo,RequiresApproval,IsActive,IsSecret,SortOrder,SurpriseJson)
    VALUES(@name,@desc,@img,@price,@stock,@max,@from,@to,@appr,@active,@secret,@sort,@surprise);
    SET @id=SCOPE_IDENTITY();
  END
  ELSE
  BEGIN
    UPDATE dbo.Rewards SET Name=@name, Description=@desc, ImageUrl=@img, Price=@price, Stock=@stock, MaxPerParticipant=@max,
      AvailableFrom=@from, AvailableTo=@to, RequiresApproval=@appr, IsActive=@active, IsSecret=@secret, SortOrder=@sort, SurpriseJson=@surprise,
      UpdatedAt=SYSUTCDATETIME()
    WHERE RewardId=@id;
    IF @@ROWCOUNT=0 BEGIN ROLLBACK; SELECT 'NotFound' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS RewardId; RETURN; END
  END
  INSERT dbo.AdminAudit(Action,Details,Actor) VALUES('SaveReward',CONCAT(N'RewardId=',@id),@Admin);
  COMMIT;
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(30)) AS Field, @id AS RewardId;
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
    dbo.fn_FlagOn('GiftAllowAnonymous') AS GiftAllowAnonymous,
    CAST(@p & dbo.fn_FlagOn('AuctionsEnabled') AS BIT) AS AuctionsEnabled,
    CAST(@p & dbo.fn_FlagOn('RafflesEnabled') AS BIT) AS RafflesEnabled;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminGetPointsSettings AS
BEGIN
  SET NOCOUNT ON;
  SELECT SettingKey, SettingValue FROM dbo.Settings
  WHERE SettingKey IN ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','PointsCurrencyName','AdminLockMinutes','MissionMaxTextLength','PointsPausedWindows',
    'RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled','GiftMin','GiftMax','GiftDailyLimit','GiftAllowAnonymous','GiftRequireApproval',
    'AuctionsEnabled','RafflesEnabled','AuctionSnipeSec','AuctionExtendSec');
END
GO
CREATE OR ALTER PROC dbo.usp_AdminSavePointsSettings @Json NVARCHAR(MAX), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, CAST(NULL AS VARCHAR(50)) AS Field; RETURN; END
  DECLARE @s TABLE(k VARCHAR(50) PRIMARY KEY, v NVARCHAR(MAX) NULL);
  INSERT @s SELECT [key], NULLIF(LTRIM(RTRIM([value])),N'') FROM OPENJSON(@Json);
  DECLARE @bad VARCHAR(50)=(SELECT TOP 1 k FROM @s WHERE k NOT IN
    ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','PointsCurrencyName','AdminLockMinutes','MissionMaxTextLength','PointsPausedWindows',
     'RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled','GiftMin','GiftMax','GiftDailyLimit','GiftAllowAnonymous','GiftRequireApproval',
     'AuctionsEnabled','RafflesEnabled','AuctionSnipeSec','AuctionExtendSec'));
  IF @bad IS NOT NULL BEGIN SELECT 'BadKey' AS Status, @bad AS Field; RETURN; END
  SELECT TOP 1 @bad=k FROM @s WHERE
       (k IN ('PointsEnabled','MissionsEnabled','PointsLeaderboardEnabled','RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled',
              'GiftAllowAnonymous','GiftRequireApproval','AuctionsEnabled','RafflesEnabled') AND ISNULL(v,'') NOT IN (N'0',N'1'))
    OR (k IN ('AuctionSnipeSec','AuctionExtendSec') AND (TRY_CONVERT(INT,v) IS NULL OR TRY_CONVERT(INT,v) NOT BETWEEN 0 AND 600))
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
  -- שלב ג׳: הצעות וכרטיסים של משתמשי בדיקה. מכירה פתוחה שמשתמש בדיקה מוביל בה מתחילה מהמחיר ההתחלתי
  UPDATE dbo.Auctions SET LeaderGuestId=NULL, LeaderBid=NULL WHERE Status='Open' AND LeaderGuestId IN (SELECT GuestId FROM @t);
  UPDATE dbo.Auctions SET WinnerGuestId=NULL WHERE WinnerGuestId IN (SELECT GuestId FROM @t);
  UPDATE dbo.Auctions SET LeaderGuestId=NULL WHERE LeaderGuestId IN (SELECT GuestId FROM @t);
  DELETE dbo.AuctionBids WHERE GuestId IN (SELECT GuestId FROM @t);
  DELETE dbo.RaffleDraws WHERE GuestId IN (SELECT GuestId FROM @t);
  DELETE dbo.RaffleTickets WHERE GuestId IN (SELECT GuestId FROM @t);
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

/* ===== למסך באולם: ההגרלה האחרונה (פתוחה, או שהוגרלה בשעתיים האחרונות). 1) ההגרלה 2) משתתפים (לאנימציה) 3) זוכים ===== */
CREATE OR ALTER PROC dbo.usp_GetShowRaffle AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @id INT=(SELECT TOP 1 RaffleId FROM dbo.Raffles
    WHERE Status='Open' OR (Status='Drawn' AND DrawnAt > DATEADD(HOUR,-2,SYSUTCDATETIME()))
    ORDER BY CASE WHEN Status='Drawn' THEN 0 ELSE 1 END, ISNULL(DrawnAt,CreatedAt) DESC);
  SELECT RaffleId, Title, ImageUrl, TicketPrice, Status, DrawnAt,
    ISNULL((SELECT SUM(Tickets) FROM dbo.RaffleTickets t WHERE t.RaffleId=r.RaffleId),0) AS TotalTickets
  FROM dbo.Raffles r WHERE RaffleId=@id;
  SELECT DISTINCT g.FullName FROM dbo.RaffleTickets t JOIN dbo.Guests g ON g.GuestId=t.GuestId WHERE t.RaffleId=@id;
  SELECT d.Position, g.FullName, f.Name AS FamilyName FROM dbo.RaffleDraws d JOIN dbo.Guests g ON g.GuestId=d.GuestId
  JOIN dbo.Families f ON f.FamilyId=g.FamilyId WHERE d.RaffleId=@id ORDER BY d.Position;
END
GO
