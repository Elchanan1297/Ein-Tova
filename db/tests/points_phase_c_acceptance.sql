-- בדיקות קבלה לשלב ג׳ (מכירה פומבית, הגרלות, תיבות הפתעה). כמו שאר הבדיקות: משפחה ומוזמני בדיקה, ניקוי בסוף.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON; SET NOCOUNT ON;
GO
IF OBJECT_ID('tempdb..#r') IS NOT NULL DROP TABLE #r;
CREATE TABLE #r(Id INT IDENTITY, Name NVARCHAR(200), Ok BIT);
IF OBJECT_ID('tempdb..#ctx') IS NOT NULL DROP TABLE #ctx;
CREATE TABLE #ctx(k VARCHAR(30) PRIMARY KEY, v INT, s NVARCHAR(400));
GO
CREATE OR ALTER PROC #check @Name NVARCHAR(200), @Ok BIT AS
BEGIN
  INSERT #r(Name,Ok) VALUES(@Name,ISNULL(@Ok,0));
  DECLARE @n INT=SCOPE_IDENTITY();
  PRINT CONCAT(CASE WHEN @Ok=1 THEN N'PASS  ' ELSE N'FAIL  ' END, @n, N'. ', @Name);
END
GO
/* ---------- הכנה ---------- */
INSERT #ctx(k,s) SELECT CONCAT('set:',SettingKey), SettingValue FROM dbo.Settings
WHERE SettingKey IN ('PointsEnabled','RewardsEnabled','AuctionsEnabled','RafflesEnabled','PointsPausedWindows','AuctionSnipeSec','AuctionExtendSec');
UPDATE dbo.Settings SET SettingValue=N'1' WHERE SettingKey IN ('PointsEnabled','RewardsEnabled','AuctionsEnabled','RafflesEnabled');
UPDATE dbo.Settings SET SettingValue=NULL WHERE SettingKey='PointsPausedWindows';
UPDATE dbo.Settings SET SettingValue=N'15' WHERE SettingKey='AuctionSnipeSec';
UPDATE dbo.Settings SET SettingValue=N'30' WHERE SettingKey='AuctionExtendSec';
-- מכירה פתוחה קיימת (אם יש) מושהית לטיוטה בזמן הבדיקה? לא: אם יש מכירה פתוחה אמיתית, הבדיקה נעצרת
IF EXISTS(SELECT 1 FROM dbo.Auctions WHERE Status='Open') RAISERROR(N'יש מכירה פתוחה: לסגור לפני הבדיקה',16,1);

INSERT dbo.Families(Name,SortOrder) VALUES(N'__בדיקת שלב ג',999);
DECLARE @f INT=SCOPE_IDENTITY();
INSERT #ctx(k,v) VALUES('fam',@f);
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'ג בודק 1','ZZPTC001',1); INSERT #ctx(k,v) VALUES('g1',SCOPE_IDENTITY());
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'ג בודק 2','ZZPTC002',1); INSERT #ctx(k,v) VALUES('g2',SCOPE_IDENTITY());
DECLARE @g INT, @k VARCHAR(100);
DECLARE c CURSOR LOCAL FOR SELECT v FROM #ctx WHERE k IN ('g1','g2');
OPEN c; FETCH NEXT FROM c INTO @g;
WHILE @@FETCH_STATUS=0
BEGIN
  SET @k=CONCAT('admin:tc-start-',@g);
  EXEC dbo.usp_AdminPointsGrant @g,'Bonus',500,N'התחלה',N'בדיקה',@k;
  FETCH NEXT FROM c INTO @g;
END
CLOSE c; DEALLOCATE c;
GO
DECLARE @g1 INT=(SELECT v FROM #ctx WHERE k='g1'), @g2 INT=(SELECT v FROM #ctx WHERE k='g2'), @ok BIT, @j NVARCHAR(MAX);

/* ---------- מכירה פומבית ---------- */
DECLARE @sa TABLE(Status VARCHAR(20), Field VARCHAR(30), AuctionId INT);
SET @j=N'{"title":"__ריקוד ראשון","startPrice":100,"step":20,"durationSec":300}';
INSERT @sa EXEC dbo.usp_AdminSaveAuction @j,N'בדיקה';
SET @j=N'{"title":"__מכירה שנייה","startPrice":50,"step":10,"durationSec":300}';
INSERT @sa EXEC dbo.usp_AdminSaveAuction @j,N'בדיקה';
DECLARE @a1 INT=(SELECT MIN(AuctionId) FROM @sa), @a2 INT=(SELECT MAX(AuctionId) FROM @sa);
INSERT #ctx(k,v) VALUES('a1',@a1),('a2',@a2);
DECLARE @o TABLE(Status VARCHAR(20));
INSERT @o EXEC dbo.usp_AdminOpenAuction @a1,N'בדיקה';
EXEC dbo.usp_AdminOpenAuction @a2,N'בדיקה';   -- נכשלת (AnotherOpen), עם ROLLBACK: לא בתוך INSERT EXEC
SET @ok=(SELECT CASE WHEN (SELECT COUNT(*) FROM dbo.Auctions WHERE Status='Open')=1 AND (SELECT Status FROM dbo.Auctions WHERE AuctionId=@a2)='Draft' THEN 1 ELSE 0 END);
EXEC #check N'רק מכירה אחת פתוחה בכל רגע', @ok;

EXEC dbo.usp_PlaceBid @g1,@a1,90,'bid-low';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.AuctionBids WHERE AuctionId=@a1) THEN 1 ELSE 0 END);
EXEC #check N'הצעה מתחת למחיר הפתיחה נדחית', @ok;
EXEC dbo.usp_PlaceBid @g1,@a1,100,'bid-1';
EXEC dbo.usp_PlaceBid @g1,@a1,100,'bid-1';
SET @ok=(SELECT CASE WHEN w.Reserved=100 AND w.Balance=500 AND (SELECT COUNT(*) FROM dbo.AuctionBids WHERE AuctionId=@a1)=1 THEN 1 ELSE 0 END
         FROM dbo.PointWallets w WHERE w.GuestId=@g1);
EXEC #check N'הצעה שומרת נקודות (לא מחייבת), ואותו מפתח פעם אחת', @ok;
EXEC dbo.usp_PlaceBid @g2,@a1,110,'bid-2';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.AuctionBids WHERE IdempotencyKey='bid-2') THEN 1 ELSE 0 END);
EXEC #check N'הצעה מתחת למדרגה נדחית', @ok;
EXEC dbo.usp_PlaceBid @g2,@a1,120,'bid-3';
SET @ok=(SELECT CASE WHEN (SELECT Reserved FROM dbo.PointWallets WHERE GuestId=@g1)=0 AND (SELECT Reserved FROM dbo.PointWallets WHERE GuestId=@g2)=120
          AND (SELECT LeaderGuestId FROM dbo.Auctions WHERE AuctionId=@a1)=@g2 THEN 1 ELSE 0 END);
EXEC #check N'הצעה גבוהה משחררת את השריון של המוביל הקודם', @ok;
EXEC dbo.usp_PlaceBid @g1,@a1,600,'bid-big';
SET @ok=(SELECT CASE WHEN (SELECT LeaderGuestId FROM dbo.Auctions WHERE AuctionId=@a1)=@g2 AND (SELECT Reserved FROM dbo.PointWallets WHERE GuestId=@g2)=120 THEN 1 ELSE 0 END);
EXEC #check N'הצעה מעל היתרה נדחית, והמוביל נשאר', @ok;
EXEC dbo.usp_SendGift @g2,@g1,450,NULL,0,'tc-gift';   -- 500-120=380 פנויות
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.PointTransfers WHERE IdempotencyKey='tc-gift') THEN 1 ELSE 0 END);
EXEC #check N'אי אפשר להשתמש בנקודות שמורות להצעה', @ok;
-- Anti-sniping: 10 שניות לסוף, הצעה מאריכה ב־30
UPDATE dbo.Auctions SET EndsAt=DATEADD(SECOND,10,SYSUTCDATETIME()) WHERE AuctionId=@a1;
DECLARE @e1 DATETIME2=(SELECT EndsAt FROM dbo.Auctions WHERE AuctionId=@a1);
EXEC dbo.usp_PlaceBid @g1,@a1,140,'bid-4';
SET @ok=(SELECT CASE WHEN DATEDIFF(SECOND,@e1,EndsAt)=30 THEN 1 ELSE 0 END FROM dbo.Auctions WHERE AuctionId=@a1);
EXEC #check N'הצעה בשניות האחרונות מאריכה את המכירה', @ok;
DECLARE @cl TABLE(Status VARCHAR(20), AlreadyClosed BIT, WinnerGuestId INT, FinalPrice INT);
EXEC dbo.usp_CloseAuction @a1,0,N'בדיקה';
SET @ok=(SELECT CASE WHEN Status='Open' THEN 1 ELSE 0 END FROM dbo.Auctions WHERE AuctionId=@a1);
EXEC #check N'אי אפשר לסגור לפני הזמן (בלי כפייה)', @ok;
DELETE @cl;
INSERT @cl EXEC dbo.usp_CloseAuction @a1,1,N'בדיקה';
INSERT @cl EXEC dbo.usp_CloseAuction @a1,1,N'בדיקה';
SET @ok=(SELECT CASE WHEN (SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g1)=360 AND (SELECT Reserved FROM dbo.PointWallets WHERE GuestId=@g1)=0
          AND (SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g2)=500 AND (SELECT Reserved FROM dbo.PointWallets WHERE GuestId=@g2)=0
          AND (SELECT COUNT(*) FROM dbo.PointTransactions WHERE Type='AuctionWin' AND SourceId=@a1)=1 THEN 1 ELSE 0 END);
EXEC #check N'סגירה מחייבת רק את הזוכה, פעם אחת (גם בסגירה כפולה)', @ok;
SET @ok=(SELECT CASE WHEN MAX(CAST(AlreadyClosed AS INT))=1 AND MIN(WinnerGuestId)=@g1 AND MAX(WinnerGuestId)=@g1 THEN 1 ELSE 0 END FROM @cl);
EXEC #check N'סגירה שנייה מחזירה את אותה תוצאה', @ok;
-- ביטול מכירה משחרר שריון
DELETE @o; INSERT @o EXEC dbo.usp_AdminOpenAuction @a2,N'בדיקה';
EXEC dbo.usp_PlaceBid @g2,@a2,50,'bid-5';
DELETE @o; INSERT @o EXEC dbo.usp_AdminCancelAuction @a2,N'בדיקה';
SET @ok=(SELECT CASE WHEN Reserved=0 AND Balance=500 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g2);
EXEC #check N'ביטול מכירה משחרר את השריון, בלי חיוב', @ok;

/* ---------- הגרלות ---------- */
DECLARE @sr TABLE(Status VARCHAR(20), Field VARCHAR(30), RaffleId INT);
SET @j=N'{"title":"__הגרלת שולחן","ticketPrice":20,"maxTicketsPerGuest":3,"winnersCount":1}';
INSERT @sr EXEC dbo.usp_AdminSaveRaffle @j,N'בדיקה';
SET @j=N'{"title":"__הגרלה לביטול","ticketPrice":10,"maxTicketsPerGuest":5,"winnersCount":1}';
INSERT @sr EXEC dbo.usp_AdminSaveRaffle @j,N'בדיקה';
DECLARE @r1 INT=(SELECT MIN(RaffleId) FROM @sr), @r2 INT=(SELECT MAX(RaffleId) FROM @sr);
INSERT #ctx(k,v) VALUES('r1',@r1),('r2',@r2);
DELETE @o; INSERT @o EXEC dbo.usp_AdminOpenRaffle @r1,N'בדיקה';
DELETE @o; INSERT @o EXEC dbo.usp_AdminOpenRaffle @r2,N'בדיקה';
EXEC dbo.usp_BuyRaffleTickets @g1,@r1,2,'tk-1';
EXEC dbo.usp_BuyRaffleTickets @g1,@r1,2,'tk-1';
EXEC dbo.usp_BuyRaffleTickets @g1,@r1,2,'tk-2';     -- 4 > 3
EXEC dbo.usp_BuyRaffleTickets @g2,@r1,1,'tk-3';
SET @ok=(SELECT CASE WHEN (SELECT SUM(Tickets) FROM dbo.RaffleTickets WHERE RaffleId=@r1 AND GuestId=@g1)=2
          AND (SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g1)=320 THEN 1 ELSE 0 END);
EXEC #check N'קניית כרטיסים: חיוב, מגבלה למשתתף, ואותו מפתח פעם אחת', @ok;
DECLARE @d1 NVARCHAR(50)=CONCAT('[',@g2,']'), @d2 NVARCHAR(50)=CONCAT('[',@g1,']');
EXEC dbo.usp_RecordRaffleDraw @r1,@d1,N'בדיקה';
SET @ok=(SELECT CASE WHEN (SELECT GuestId FROM dbo.RaffleDraws WHERE RaffleId=@r1 AND Position=1)=@g2 AND (SELECT Status FROM dbo.Raffles WHERE RaffleId=@r1)='Drawn' THEN 1 ELSE 0 END);
EXEC #check N'הגרלה נרשמת', @ok;
EXEC dbo.usp_RecordRaffleDraw @r1,@d2,N'בדיקה';
SET @ok=(SELECT CASE WHEN (SELECT COUNT(*) FROM dbo.RaffleDraws WHERE RaffleId=@r1)=1 AND (SELECT GuestId FROM dbo.RaffleDraws WHERE RaffleId=@r1)=@g2 THEN 1 ELSE 0 END);
EXEC #check N'הגרלה שנייה לא משנה את התוצאה', @ok;
EXEC dbo.usp_BuyRaffleTickets @g2,@r1,1,'tk-4';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.RaffleTickets WHERE IdempotencyKey='tk-4') THEN 1 ELSE 0 END);
EXEC #check N'אחרי ההגרלה אי אפשר לקנות כרטיסים', @ok;
EXEC dbo.usp_BuyRaffleTickets @g2,@r2,3,'tk-5';
DELETE @o; INSERT @o EXEC dbo.usp_AdminCancelRaffle @r2,N'בדיקה';
SET @ok=(SELECT CASE WHEN Balance=480 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g2);   -- 500-20 (r1), ו־30 חזרו
EXEC #check N'ביטול הגרלה מחזיר את כל הכרטיסים', @ok;

/* ---------- תיבות הפתעה ---------- */
DECLARE @rw TABLE(Status VARCHAR(20), Field VARCHAR(30), RewardId INT);
SET @j=N'{"name":"__תיבה","price":10,"isActive":true,"surprise":[{"text":"הפתעה אחת","weight":1}]}';
INSERT @rw EXEC dbo.usp_AdminSaveReward @j,N'בדיקה';
SET @j=N'{"name":"__תיבה באישור","price":10,"isActive":true,"requiresApproval":true,"surprise":[{"text":"סוד","weight":1},{"text":"סוד","weight":3}]}';
INSERT @rw EXEC dbo.usp_AdminSaveReward @j,N'בדיקה';
SET @j=N'{"name":"__תיבה שבורה","price":10,"isActive":true,"surprise":[{"text":"","weight":1}]}';
INSERT @rw EXEC dbo.usp_AdminSaveReward @j,N'בדיקה';
SET @ok=(SELECT CASE WHEN EXISTS(SELECT 1 FROM @rw WHERE Status='BadValue' AND Field='surprise') THEN 1 ELSE 0 END);
EXEC #check N'הפתעה בלי טקסט נדחית', @ok;
DECLARE @b1 INT=(SELECT RewardId FROM @rw WHERE Status='OK' AND RewardId=(SELECT MIN(RewardId) FROM @rw WHERE Status='OK')),
        @b2 INT=(SELECT MAX(RewardId) FROM @rw WHERE Status='OK');
INSERT #ctx(k,v) VALUES('b1',@b1),('b2',@b2);
EXEC dbo.usp_RedeemReward @g1,@b1,'box-1';
SET @ok=(SELECT CASE WHEN RevealText=N'הפתעה אחת' THEN 1 ELSE 0 END FROM dbo.RewardRedemptions WHERE GuestId=@g1 AND RewardId=@b1);
EXEC #check N'תיבת הפתעה חושפת את התוכן בקנייה', @ok;
EXEC dbo.usp_RedeemReward @g1,@b2,'box-2';
CREATE TABLE #my(RedemptionId INT, RewardId INT, Name NVARCHAR(120), Price INT, Status VARCHAR(12), Note NVARCHAR(300), CreatedAt DATETIME2,
  DecidedAt DATETIME2, DeliveredAt DATETIME2, RevealText NVARCHAR(500), RevealImageUrl NVARCHAR(300));
INSERT #my EXEC dbo.usp_GetMyRedemptions @g1;
SET @ok=(SELECT CASE WHEN RevealText IS NULL THEN 1 ELSE 0 END FROM #my WHERE RewardId=@b2);
EXEC #check N'בתגמול באישור: ההפתעה נחשפת רק אחרי אישור', @ok;
DROP TABLE #my;

/* ---------- יומן ---------- */
SET @ok=(SELECT CASE WHEN COUNT(*)=0 THEN 1 ELSE 0 END FROM dbo.PointWallets w
         WHERE w.GuestId IN (@g1,@g2) AND (w.Balance<>(SELECT ISNULL(SUM(Amount),0) FROM dbo.PointTransactions t WHERE t.GuestId=w.GuestId) OR w.Reserved<0 OR w.Reserved>w.Balance));
EXEC #check N'היתרה = סכום התנועות, והשריון תקין', @ok;
GO
/* ---------- ניקוי ---------- */
DECLARE @f INT=(SELECT v FROM #ctx WHERE k='fam');
EXEC dbo.usp_AdminResetTestData N'בדיקה';
DELETE dbo.AuctionBids WHERE AuctionId IN (SELECT v FROM #ctx WHERE k IN ('a1','a2'));
DELETE dbo.Auctions WHERE AuctionId IN (SELECT v FROM #ctx WHERE k IN ('a1','a2'));
DELETE dbo.RaffleDraws WHERE RaffleId IN (SELECT v FROM #ctx WHERE k IN ('r1','r2'));
DELETE dbo.RaffleTickets WHERE RaffleId IN (SELECT v FROM #ctx WHERE k IN ('r1','r2'));
DELETE dbo.Raffles WHERE RaffleId IN (SELECT v FROM #ctx WHERE k IN ('r1','r2'));
DELETE dbo.Rewards WHERE RewardId IN (SELECT v FROM #ctx WHERE k IN ('b1','b2'));
DELETE dbo.Guests WHERE FamilyId=@f;
DELETE dbo.Families WHERE FamilyId=@f;
DELETE dbo.AdminAudit WHERE Actor=N'בדיקה';
UPDATE t SET SettingValue=c.s FROM dbo.Settings t JOIN #ctx c ON c.k=CONCAT('set:',t.SettingKey);
DECLARE @fail INT=(SELECT COUNT(*) FROM #r WHERE Ok=0), @all INT=(SELECT COUNT(*) FROM #r);
PRINT CONCAT(N'---- ', @all-@fail, N'/', @all, N' עברו');
IF @fail>0 RAISERROR(N'יש בדיקות שנכשלו',16,1);
GO
