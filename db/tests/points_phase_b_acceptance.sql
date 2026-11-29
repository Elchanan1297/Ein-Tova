-- בדיקות קבלה לשלב ב׳ (חנות, שריון, מתנות, יעד, בזק, קיר המסך). כמו points_acceptance.sql:
-- יוצר משפחה ומוזמני בדיקה, מחזיר את הדגלים ומנקה בסוף. לא נוגע בנתוני אמת.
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
/* ---------- הכנה: שמירת הדגלים, ומצב ידוע ---------- */
INSERT #ctx(k,s) SELECT CONCAT('set:',SettingKey), SettingValue FROM dbo.Settings
WHERE SettingKey IN ('PointsEnabled','MissionsEnabled','RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled','GiftMin','GiftMax',
  'GiftDailyLimit','GiftAllowAnonymous','GiftRequireApproval','PointsPausedWindows','GoalTarget');
INSERT #ctx(k,v) SELECT 'msCount', COUNT(*) FROM dbo.FamilyGoalMilestones;
UPDATE dbo.Settings SET SettingValue=N'1' WHERE SettingKey IN ('PointsEnabled','MissionsEnabled','RewardsEnabled','GiftsEnabled','GoalEnabled','FlashEnabled','GiftRequireApproval');
UPDATE dbo.Settings SET SettingValue=N'0' WHERE SettingKey='GiftAllowAnonymous';
UPDATE dbo.Settings SET SettingValue=N'10' WHERE SettingKey='GiftMin';
UPDATE dbo.Settings SET SettingValue=N'500' WHERE SettingKey='GiftMax';
UPDATE dbo.Settings SET SettingValue=N'3' WHERE SettingKey='GiftDailyLimit';
UPDATE dbo.Settings SET SettingValue=NULL WHERE SettingKey='PointsPausedWindows';

-- משימות קיימות (אמיתיות או לדוגמה) מושהות בזמן הבדיקה, כדי שלא יזכו את משתמשי הבדיקה. חוזרות בסוף
IF OBJECT_ID('tempdb..#activeMissions') IS NOT NULL DROP TABLE #activeMissions;
SELECT MissionId INTO #activeMissions FROM dbo.Missions WHERE IsActive=1;
UPDATE dbo.Missions SET IsActive=0 WHERE IsActive=1;
INSERT dbo.Families(Name,SortOrder) VALUES(N'__בדיקת שלב ב',999);
DECLARE @f INT=SCOPE_IDENTITY();
INSERT #ctx(k,v) VALUES('fam',@f);
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'ב בודק 1','ZZPTB001',1); INSERT #ctx(k,v) VALUES('g1',SCOPE_IDENTITY());
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'ב בודק 2','ZZPTB002',1); INSERT #ctx(k,v) VALUES('g2',SCOPE_IDENTITY());
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'ב בודק 3','ZZPTB003',1); INSERT #ctx(k,v) VALUES('g3',SCOPE_IDENTITY());

-- נקודות התחלה: 300 לכל אחד (בונוס מנהל)
DECLARE @g INT, @k VARCHAR(100);
DECLARE c CURSOR LOCAL FOR SELECT v FROM #ctx WHERE k IN ('g1','g2','g3');
OPEN c; FETCH NEXT FROM c INTO @g;
WHILE @@FETCH_STATUS=0
BEGIN
  SET @k=CONCAT('admin:tb-start-',@g);
  EXEC dbo.usp_AdminPointsGrant @g,'Bonus',300,N'התחלה',N'בדיקה',@k;
  FETCH NEXT FROM c INTO @g;
END
CLOSE c; DEALLOCATE c;

DECLARE @j NVARCHAR(MAX);
DECLARE @rw TABLE(Status VARCHAR(20), Field VARCHAR(30), RewardId INT);
SET @j=N'{"name":"__ספל","price":100,"stock":1,"isActive":true}';
INSERT @rw EXEC dbo.usp_AdminSaveReward @j,N'בדיקה';
SET @j=N'{"name":"__ריקוד עם אבא","price":200,"requiresApproval":true,"isActive":true}';
INSERT @rw EXEC dbo.usp_AdminSaveReward @j,N'בדיקה';
INSERT #ctx(k,v) SELECT CONCAT('r',ROW_NUMBER() OVER(ORDER BY RewardId)), RewardId FROM @rw;
GO
DECLARE @g1 INT=(SELECT v FROM #ctx WHERE k='g1'), @g2 INT=(SELECT v FROM #ctx WHERE k='g2'), @g3 INT=(SELECT v FROM #ctx WHERE k='g3'),
  @r1 INT=(SELECT v FROM #ctx WHERE k='r1'), @r2 INT=(SELECT v FROM #ctx WHERE k='r2'), @ok BIT, @j NVARCHAR(MAX);
DECLARE @x TABLE(Status VARCHAR(20), Duplicate BIT, RedemptionId INT, RedemptionStatus VARCHAR(12), Price INT);

/* ---------- חנות בלי אישור ---------- */
EXEC dbo.usp_RedeemReward @g1,@r1,'buy-1';
EXEC dbo.usp_RedeemReward @g1,@r1,'buy-1';
SET @ok=(SELECT CASE WHEN w.Balance=200 AND r.Stock=0 AND (SELECT COUNT(*) FROM dbo.RewardRedemptions WHERE GuestId=@g1)=1 THEN 1 ELSE 0 END
         FROM dbo.PointWallets w CROSS JOIN dbo.Rewards r WHERE w.GuestId=@g1 AND r.RewardId=@r1);
EXEC #check N'רכישה מעדכנת יתרה ומלאי יחד, ואותו מפתח פעם אחת', @ok;
EXEC dbo.usp_RedeemReward @g2,@r1,'buy-2';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.RewardRedemptions WHERE GuestId=@g2) AND Balance=300 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g2);
EXEC #check N'מלאי נגמר: אין רכישה ואין חיוב', @ok;
SET @ok=(SELECT CASE WHEN CountsTowardGoal=0 AND Amount=-100 THEN 1 ELSE 0 END FROM dbo.PointTransactions WHERE GuestId=@g1 AND Type='RewardPurchase');
EXEC #check N'רכישה לא מורידה מהיעד (לא נספרת בו)', @ok;

/* ---------- שריון: תגמול באישור ---------- */
EXEC dbo.usp_RedeemReward @g1,@r2,'buy-3';   -- 200 שמורים מתוך 200
SET @ok=(SELECT CASE WHEN Balance=200 AND Reserved=200 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'תגמול באישור: הנקודות שמורות, לא נלקחות', @ok;
EXEC dbo.usp_SendGift @g1,@g2,50,NULL,0,'gift-reserved';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.PointTransfers WHERE IdempotencyKey='gift-reserved') THEN 1 ELSE 0 END);
EXEC #check N'אי אפשר להשתמש בנקודות שמורות', @ok;
DECLARE @t INT=(SELECT TOP 1 TxnId FROM dbo.PointTransactions WHERE GuestId=@g1 AND Type='AdminBonus');
EXEC dbo.usp_AdminPointsReverse @t,N'בדיקה',N'בדיקה';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.PointTransactions WHERE ReversalOfId=@t) THEN 1 ELSE 0 END);
EXEC #check N'ביטול תנועה לא יכול לרדת מתחת לשמור', @ok;
DECLARE @red INT=(SELECT RedemptionId FROM dbo.RewardRedemptions WHERE GuestId=@g1 AND RewardId=@r2);
EXEC dbo.usp_AdminRedemptionDecide @red,'Approve',NULL,N'בדיקה';
EXEC dbo.usp_AdminRedemptionDecide @red,'Approve',NULL,N'בדיקה';
SET @ok=(SELECT CASE WHEN Balance=0 AND Reserved=0 AND (SELECT COUNT(*) FROM dbo.PointTransactions WHERE GuestId=@g1 AND Type='RewardPurchase')=2 THEN 1 ELSE 0 END
         FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'אישור מימוש מחייב מהשריון, פעם אחת', @ok;
EXEC dbo.usp_RedeemReward @g2,@r2,'buy-4';
SET @red=(SELECT RedemptionId FROM dbo.RewardRedemptions WHERE GuestId=@g2 AND RewardId=@r2);
EXEC dbo.usp_AdminRedemptionDecide @red,'Reject',N'נגמר הזמן',N'בדיקה';
SET @ok=(SELECT CASE WHEN Balance=300 AND Reserved=0 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g2);
EXEC #check N'דחיית מימוש ממתין משחררת את השריון', @ok;
SET @red=(SELECT RedemptionId FROM dbo.RewardRedemptions WHERE GuestId=@g1 AND RewardId=@r1);
EXEC dbo.usp_AdminRedemptionDecide @red,'Reject',NULL,N'בדיקה';
SET @ok=(SELECT CASE WHEN w.Balance=100 AND r.Stock=1 AND t.CountsTowardGoal=0 THEN 1 ELSE 0 END
         FROM dbo.PointWallets w CROSS JOIN dbo.Rewards r CROSS JOIN dbo.PointTransactions t
         WHERE w.GuestId=@g1 AND r.RewardId=@r1 AND t.GuestId=@g1 AND t.Type='Refund');
EXEC #check N'ביטול מימוש שאושר: החזר מלא, המלאי חוזר, ההחזר לא נספר ביעד', @ok;

/* ---------- מתנות ---------- */
DECLARE @before INT=(SELECT SUM(Balance) FROM dbo.PointWallets WHERE GuestId IN (@g1,@g2,@g3));
EXEC dbo.usp_SendGift @g2,@g3,100,N'מזל טוב!',0,'gift-1';
EXEC dbo.usp_SendGift @g2,@g3,100,N'מזל טוב!',0,'gift-1';
SET @ok=(SELECT CASE WHEN (SELECT SUM(Balance) FROM dbo.PointWallets WHERE GuestId IN (@g1,@g2,@g3))=@before
          AND (SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g2)=200 AND (SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g3)=400
          AND (SELECT COUNT(*) FROM dbo.PointTransfers WHERE FromGuestId=@g2)=1 THEN 1 ELSE 0 END);
EXEC #check N'העברה לא יוצרת נקודות, ואותו מפתח פעם אחת', @ok;
SET @ok=(SELECT CASE WHEN COUNT(*)=2 AND SUM(CAST(CountsTowardGoal AS INT))=0 THEN 1 ELSE 0 END FROM dbo.PointTransactions WHERE SourceType='Transfer' AND GuestId IN (@g2,@g3));
EXEC #check N'מתנות לא נספרות ביעד', @ok;
SET @ok=(SELECT CASE WHEN Message IS NULL AND MessagePending=1 THEN 1 ELSE 0 END
         FROM (SELECT t.MessageStatus, CASE WHEN t.MessageStatus='Approved' THEN t.Message END AS Message,
                 CAST(CASE WHEN t.MessageStatus='Pending' THEN 1 ELSE 0 END AS BIT) AS MessagePending
               FROM dbo.PointTransfers t WHERE t.FromGuestId=@g2) x);
EXEC #check N'ההקדשה לא נחשפת למקבל לפני אישור', @ok;
DECLARE @tr INT=(SELECT TransferId FROM dbo.PointTransfers WHERE FromGuestId=@g2);
EXEC dbo.usp_AdminGiftMessageDecide @tr,1,N'בדיקה';
SET @ok=(SELECT CASE WHEN MessageStatus='Approved' THEN 1 ELSE 0 END FROM dbo.PointTransfers WHERE TransferId=@tr);
EXEC #check N'אחרי אישור ההקדשה נחשפת', @ok;
EXEC dbo.usp_SendGift @g2,@g2,50,NULL,0,'gift-self';
EXEC dbo.usp_SendGift @g2,@g3,5,NULL,0,'gift-min';
EXEC dbo.usp_SendGift @g2,@g3,1000,NULL,0,'gift-max';
EXEC dbo.usp_SendGift @g2,@g3,50,NULL,1,'gift-anon';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.PointTransfers WHERE IdempotencyKey IN ('gift-self','gift-min','gift-max','gift-anon')) THEN 1 ELSE 0 END);
EXEC #check N'לא לעצמך, לא מתחת למינימום / מעל המקסימום, לא בעילום שם כשכבוי', @ok;
EXEC dbo.usp_SendGift @g1,@g2,200,NULL,0,'gift-over';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.PointTransfers WHERE IdempotencyKey='gift-over') THEN 1 ELSE 0 END);
EXEC #check N'אי אפשר לתת יותר מהיתרה', @ok;
EXEC dbo.usp_SendGift @g3,@g1,10,NULL,0,'gift-d1';
EXEC dbo.usp_SendGift @g3,@g1,10,NULL,0,'gift-d2';
EXEC dbo.usp_SendGift @g3,@g1,10,NULL,0,'gift-d3';
EXEC dbo.usp_SendGift @g3,@g1,10,NULL,0,'gift-d4';
SET @ok=(SELECT CASE WHEN COUNT(*)=3 THEN 1 ELSE 0 END FROM dbo.PointTransfers WHERE FromGuestId=@g3);
EXEC #check N'מגבלת מתנות ליום', @ok;

/* ---------- יעד ואבני דרך (זמנית IsTest=0, כדי שהנקודות ייספרו) ---------- */
IF OBJECT_ID('tempdb..#msBackup') IS NOT NULL DROP TABLE #msBackup;
SELECT Threshold, Title, Message, ReachedAt INTO #msBackup FROM dbo.FamilyGoalMilestones;
UPDATE dbo.Guests SET IsTest=0 WHERE GuestId=@g1;
DECLARE @cur INT=dbo.fn_GoalPoints();
DECLARE @gj NVARCHAR(MAX)=CONCAT(N'{"target":',@cur+100000,N',"milestones":[{"threshold":',@cur+30,N',"title":"__אבן 1","message":"הפתעה"},{"threshold":',@cur+99999,N',"title":"__אבן 2"}]}');
DECLARE @sg TABLE(Status VARCHAR(20), Field VARCHAR(30));
INSERT @sg EXEC dbo.usp_AdminSaveGoal @gj,N'בדיקה';
DECLARE @ms TABLE(MilestoneId INT, Threshold INT, Title NVARCHAR(120), Message NVARCHAR(400));
INSERT @ms EXEC dbo.usp_GoalCheckMilestones;
SET @ok=(SELECT CASE WHEN COUNT(*)=0 THEN 1 ELSE 0 END FROM @ms);
EXEC #check N'אבן דרך לא מושגת לפני הזמן', @ok;
EXEC dbo.usp_AdminPointsGrant @g1,'Bonus',50,N'יעד',N'בדיקה','admin:tb-goal';
INSERT @ms EXEC dbo.usp_GoalCheckMilestones;
INSERT @ms EXEC dbo.usp_GoalCheckMilestones;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 AND MAX(Title)=N'__אבן 1' THEN 1 ELSE 0 END FROM @ms);
EXEC #check N'אבן דרך מופעלת פעם אחת', @ok;
EXEC dbo.usp_SendGift @g1,@g2,10,NULL,0,'gift-goal';
SET @ok=(SELECT CASE WHEN dbo.fn_GoalPoints()=@cur+50 THEN 1 ELSE 0 END);
EXEC #check N'היעד סופר רק צבירה מפעילות (לא מתנות)', @ok;
UPDATE dbo.Guests SET IsTest=1 WHERE GuestId=@g1;
SET @ok=(SELECT CASE WHEN dbo.fn_GoalPoints()=@cur-300 THEN 1 ELSE 0 END);
EXEC #check N'משתמשי בדיקה לא נספרים ביעד', @ok;

/* ---------- בזק ---------- */
DECLARE @m TABLE(Status VARCHAR(20), Field VARCHAR(30), MissionId INT);
SET @j=N'{"title":"__בזק","points":10,"multiplier":2,"kind":"Flash","inputType":"SimpleConfirm","requiresApproval":false,"isActive":true}';
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
DECLARE @fm INT=(SELECT MissionId FROM @m);
INSERT #ctx(k,v) VALUES('flash',@fm);
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.fn_GuestMissionState(@g2) WHERE MissionId=@fm AND State='Available') THEN 1 ELSE 0 END);
EXEC #check N'בזק לא פתוחה לפני הפעלה', @ok;
DECLARE @lf TABLE(Status VARCHAR(20), ClosesAt DATETIME2);
INSERT @lf EXEC dbo.usp_AdminLaunchFlash @fm,5,N'בדיקה';
SET @ok=(SELECT CASE WHEN State='Available' AND Points=20 THEN 1 ELSE 0 END FROM dbo.fn_GuestMissionState(@g2) WHERE MissionId=@fm);
EXEC #check N'אחרי הפעלה: פתוחה עם מכפיל', @ok;
UPDATE dbo.Settings SET SettingValue=N'0' WHERE SettingKey='FlashEnabled';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.fn_GuestMissionState(@g2) WHERE MissionId=@fm) THEN 1 ELSE 0 END);
EXEC #check N'דגל בזק כבוי: המשימה נעלמת', @ok;
UPDATE dbo.Settings SET SettingValue=N'1' WHERE SettingKey='FlashEnabled';
DECLARE @b2 INT=(SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g2);
EXEC dbo.usp_SubmitMission @g2,@fm,'flash-1';
SET @ok=(SELECT CASE WHEN Balance=@b2+20 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g2);
EXEC #check N'הגשה לבזק מזכה עם המכפיל', @ok;

/* ---------- קיר המסך: רק מאושר ומפורסם ל־Screen ---------- */
SET @j=N'{"title":"__ברכה למסך","points":5,"kind":"Manual","inputType":"ShortText","isActive":true}';
DELETE @m; INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
DECLARE @wm INT=(SELECT MissionId FROM @m);
INSERT #ctx(k,v) VALUES('wall',@wm);
EXEC dbo.usp_SubmitMission @g3,@wm,'wall-1',N'אבא אלוף';
DECLARE @ws INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE MissionId=@wm);
CREATE TABLE #wall(SubmissionId INT, GuestName NVARCHAR(100), FamilyName NVARCHAR(100), MissionTitle NVARCHAR(120), InputType VARCHAR(20), PayloadText NVARCHAR(2000), MediaKind VARCHAR(10), PublishedAt DATETIME2);
EXEC dbo.usp_AdminSubmissionDecide @ws,'Approve',N'בדיקה';
INSERT #wall EXEC dbo.usp_GetScreenWall;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM #wall WHERE SubmissionId=@ws) THEN 1 ELSE 0 END);
EXEC #check N'מאושר ופרטי: לא במסך', @ok;
DECLARE @pb TABLE(Status VARCHAR(20));
INSERT @pb EXEC dbo.usp_AdminSubmissionPublish @ws,'Screen',NULL,N'בדיקה';
DELETE #wall; INSERT #wall EXEC dbo.usp_GetScreenWall;
SET @ok=(SELECT CASE WHEN EXISTS(SELECT 1 FROM #wall WHERE SubmissionId=@ws) THEN 1 ELSE 0 END);
EXEC #check N'פורסם למסך: מופיע', @ok;
INSERT @pb EXEC dbo.usp_AdminSubmissionPublish @ws,'Private',NULL,N'בדיקה';
DELETE #wall; INSERT #wall EXEC dbo.usp_GetScreenWall;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM #wall WHERE SubmissionId=@ws) THEN 1 ELSE 0 END);
EXEC #check N'הוסר מהפרסום: נעלם מהמסך', @ok;
DROP TABLE #wall;

/* ---------- היתרה = סכום התנועות, לכל משתמשי הבדיקה ---------- */
SET @ok=(SELECT CASE WHEN COUNT(*)=0 THEN 1 ELSE 0 END FROM dbo.PointWallets w
         WHERE w.GuestId IN (@g1,@g2,@g3) AND w.Balance<>(SELECT ISNULL(SUM(Amount),0) FROM dbo.PointTransactions t WHERE t.GuestId=w.GuestId));
EXEC #check N'בכל הארנקים: היתרה = סכום התנועות', @ok;
GO
/* ---------- ניקוי ---------- */
DECLARE @f INT=(SELECT v FROM #ctx WHERE k='fam');
EXEC dbo.usp_AdminResetTestData N'בדיקה';
DELETE dbo.PointTransfers WHERE FromGuestId IN (SELECT GuestId FROM dbo.Guests WHERE FamilyId=@f) OR ToGuestId IN (SELECT GuestId FROM dbo.Guests WHERE FamilyId=@f);
DELETE dbo.Missions WHERE MissionId IN (SELECT v FROM #ctx WHERE k IN ('flash','wall'));
DELETE dbo.Rewards WHERE RewardId IN (SELECT v FROM #ctx WHERE k IN ('r1','r2'));
DELETE dbo.Guests WHERE FamilyId=@f;
DELETE dbo.Families WHERE FamilyId=@f;
DELETE dbo.FamilyGoalMilestones;
IF OBJECT_ID('tempdb..#msBackup') IS NOT NULL
  INSERT dbo.FamilyGoalMilestones(Threshold,Title,Message,ReachedAt) SELECT Threshold,Title,Message,ReachedAt FROM #msBackup;
UPDATE dbo.Missions SET IsActive=1 WHERE MissionId IN (SELECT MissionId FROM #activeMissions);
DELETE dbo.AdminAudit WHERE Actor=N'בדיקה';
UPDATE t SET SettingValue=c.s FROM dbo.Settings t JOIN #ctx c ON c.k=CONCAT('set:',t.SettingKey);
DECLARE @fail INT=(SELECT COUNT(*) FROM #r WHERE Ok=0), @all INT=(SELECT COUNT(*) FROM #r);
PRINT CONCAT(N'---- ', @all-@fail, N'/', @all, N' עברו');
IF @fail>0 RAISERROR(N'יש בדיקות שנכשלו',16,1);
GO
