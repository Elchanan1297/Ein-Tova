-- בדיקות קבלה לנקודות ומשימות (שלב א׳). רץ על מסד פיתוח, יוצר משפחה ומוזמני בדיקה (IsTest=1) ומנקה בסוף.
-- לא נוגע בנתוני אמת. הדגלים חוזרים למצבם המקורי. כל בדיקה מדפיסה PASS / FAIL, ובסוף סיכום.
-- הרצה: sqlcmd -S ... -d EinTova -I -f 65001 -i db\tests\points_acceptance.sql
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
INSERT #ctx(k,s) SELECT 'flagP',SettingValue FROM dbo.Settings WHERE SettingKey='PointsEnabled';
INSERT #ctx(k,s) SELECT 'flagM',SettingValue FROM dbo.Settings WHERE SettingKey='MissionsEnabled';
INSERT #ctx(k,s) SELECT 'paused',SettingValue FROM dbo.Settings WHERE SettingKey='PointsPausedWindows';
UPDATE dbo.Settings SET SettingValue=N'1' WHERE SettingKey IN ('PointsEnabled','MissionsEnabled');
UPDATE dbo.Settings SET SettingValue=NULL WHERE SettingKey='PointsPausedWindows';

-- משימות קיימות (אמיתיות או לדוגמה) מושהות בזמן הבדיקה, כדי שלא יזכו את משתמשי הבדיקה. חוזרות בסוף
IF OBJECT_ID('tempdb..#activeMissions') IS NOT NULL DROP TABLE #activeMissions;
SELECT MissionId INTO #activeMissions FROM dbo.Missions WHERE IsActive=1;
UPDATE dbo.Missions SET IsActive=0 WHERE IsActive=1;
INSERT dbo.Families(Name,SortOrder) VALUES(N'__בדיקת נקודות',999);
DECLARE @f INT=SCOPE_IDENTITY();
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'בודק 1','ZZPTS001',1);
INSERT #ctx(k,v) VALUES('g1',SCOPE_IDENTITY());
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'בודק 2','ZZPTS002',1);
INSERT #ctx(k,v) VALUES('g2',SCOPE_IDENTITY());
INSERT #ctx(k,v) VALUES('fam',@f);
INSERT dbo.Families(Name,SortOrder) VALUES(N'__בדיקת נקודות 2',999);
DECLARE @f2 INT=SCOPE_IDENTITY();
INSERT #ctx(k,v) VALUES('fam2',@f2);

DECLARE @j NVARCHAR(MAX);
DECLARE @m TABLE(Status VARCHAR(20), Field VARCHAR(30), MissionId INT);
SET @j=N'{"title":"__ברכה לאבא","points":50,"kind":"Manual","inputType":"LongText","requiresApproval":false,"isActive":true}';
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
SET @j=N'{"title":"__אישור פשוט","points":10,"kind":"Manual","inputType":"SimpleConfirm","requiresApproval":false,"isActive":true}';
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
SET @j=N'{"title":"__סיום המשחק","points":150,"kind":"Auto","autoEvent":"GameFinished","isActive":true}';
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
SET @j=CONCAT(N'{"title":"__רק למשפחה אחרת","points":5,"kind":"Manual","inputType":"SimpleConfirm","requiresApproval":false,"isActive":true,"familyIds":[',@f2,N']}');
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
INSERT #ctx(k,v) SELECT CONCAT('m',ROW_NUMBER() OVER(ORDER BY MissionId)),MissionId FROM @m;
GO
DECLARE @g1 INT=(SELECT v FROM #ctx WHERE k='g1'), @g2 INT=(SELECT v FROM #ctx WHERE k='g2'),
  @m1 INT=(SELECT v FROM #ctx WHERE k='m1'), @m2 INT=(SELECT v FROM #ctx WHERE k='m2'), @m3 INT=(SELECT v FROM #ctx WHERE k='m3'),
  @ok BIT;

SET @ok=(SELECT CASE WHEN RequiresApproval=1 THEN 1 ELSE 0 END FROM dbo.Missions WHERE MissionId=@m1);
EXEC #check N'תוכן חופשי תמיד דורש אישור (גם אם נשלח false)', @ok;

/* ---------- הגשה לא מזכה לפני אישור ---------- */
EXEC dbo.usp_SubmitMission @g1,@m1,'k-001',N'מזל טוב אבא';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.PointTransactions WHERE GuestId=@g1) THEN 1 ELSE 0 END);
EXEC #check N'שליחת ברכה אינה מזכה לפני אישור', @ok;

EXEC dbo.usp_SubmitMission @g1,@m1,'k-001',N'מזל טוב אבא';
EXEC dbo.usp_SubmitMission @g1,@m1,'k-002',N'עוד פעם';
SET @ok=(SELECT CASE WHEN COUNT(*)=1 THEN 1 ELSE 0 END FROM dbo.MissionSubmissions WHERE GuestId=@g1 AND MissionId=@m1);
EXEC #check N'הגשה חוזרת (אותו מפתח / הגשה פתוחה) לא יוצרת כפילות', @ok;

DECLARE @s1 INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE GuestId=@g1 AND MissionId=@m1);
INSERT #ctx(k,v) VALUES('s1',@s1);

/* ---------- פרטיות ---------- */
CREATE TABLE #media(Kind VARCHAR(10), MediaKey VARCHAR(64), MediaType VARCHAR(40));
UPDATE dbo.MissionSubmissions SET MediaKind='image', MediaKey='zz-test', MediaType='image/webp' WHERE SubmissionId=@s1;
INSERT #media EXEC dbo.usp_GetSubmissionMedia @s1,@g2;
SET @ok=(SELECT CASE WHEN COUNT(*)=0 THEN 1 ELSE 0 END FROM #media);
EXEC #check N'מוזמן אחר לא מקבל קובץ של הגשה פרטית', @ok;
DELETE #media;
INSERT #media EXEC dbo.usp_GetSubmissionMedia @s1,@g1;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 THEN 1 ELSE 0 END FROM #media);
EXEC #check N'הבעלים כן מקבל את הקובץ שלו', @ok;
UPDATE dbo.MissionSubmissions SET MediaKind=NULL, MediaKey=NULL, MediaType=NULL WHERE SubmissionId=@s1;
DROP TABLE #media;

/* ---------- נעילת מנהל ---------- */
EXEC dbo.usp_AdminSubmissionLock @s1,N'אדמין א';
EXEC dbo.usp_AdminSubmissionDecide @s1,'Approve',N'אדמין ב';
SET @ok=(SELECT CASE WHEN Status='PendingApproval' THEN 1 ELSE 0 END FROM dbo.MissionSubmissions WHERE SubmissionId=@s1);
EXEC #check N'מנהל שני לא מטפל בפריט נעול', @ok;

/* ---------- אישור פעם אחת ---------- */
EXEC dbo.usp_AdminSubmissionDecide @s1,'Approve',N'אדמין א';
EXEC dbo.usp_AdminSubmissionDecide @s1,'Approve',N'אדמין א';
DECLARE @tmp TABLE(SubmissionId INT, Status VARCHAR(20), GuestId INT, Amount INT);
DECLARE @bulk NVARCHAR(50)=CONCAT('[',@s1,']');
INSERT @tmp EXEC dbo.usp_AdminSubmissionsApproveBulk @bulk,N'אדמין ב';
SET @ok=(SELECT CASE WHEN COUNT(*)=1 AND SUM(Amount)=50 THEN 1 ELSE 0 END FROM dbo.PointTransactions WHERE GuestId=@g1);
EXEC #check N'אישור כפול (וגם אישור מרוכז אחריו) מזכה פעם אחת', @ok;
SET @ok=(SELECT CASE WHEN Balance=50 AND TotalEarned=50 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'היתרה תואמת לתנועות', @ok;
SET @ok=(SELECT CASE WHEN Visibility='Private' AND NOT EXISTS(SELECT 1 FROM dbo.ContentPublications WHERE SubmissionId=@s1) THEN 1 ELSE 0 END
         FROM dbo.MissionSubmissions WHERE SubmissionId=@s1);
EXEC #check N'אישור אינו מפרסם אוטומטית', @ok;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 THEN 1 ELSE 0 END FROM dbo.Notifications WHERE GuestId=@g1 AND Type='SubmissionApproved');
EXEC #check N'התראה אחת על האישור', @ok;

/* ---------- אישור פשוט בלי מנהל ---------- */
EXEC dbo.usp_SubmitMission @g1,@m2,'k-003';
SET @ok=(SELECT CASE WHEN Balance=60 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'אישור פשוט בלי אישור מנהל מזכה מיד', @ok;

/* ---------- קהל יעד ---------- */
DECLARE @m4 INT=(SELECT v FROM #ctx WHERE k='m4');
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.fn_GuestMissionState(@g1) WHERE MissionId=@m4) THEN 1 ELSE 0 END);
EXEC #check N'משימה למשפחה אחרת לא נראית', @ok;
EXEC dbo.usp_SubmitMission @g1,@m4,'k-004';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MissionSubmissions WHERE MissionId=@m4) THEN 1 ELSE 0 END);
EXEC #check N'אי אפשר להגיש למשימה שלא בקהל היעד', @ok;

/* ---------- החזרה לתיקון ---------- */
EXEC dbo.usp_SubmitMission @g2,@m1,'k-101',N'טיוטה';
DECLARE @s2 INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE GuestId=@g2 AND MissionId=@m1);
EXEC dbo.usp_AdminSubmissionDecide @s2,'Revise',N'אדמין א';
SET @ok=(SELECT CASE WHEN Status='PendingApproval' THEN 1 ELSE 0 END FROM dbo.MissionSubmissions WHERE SubmissionId=@s2);
EXEC #check N'החזרה לתיקון בלי הערה נחסמת', @ok;
EXEC dbo.usp_AdminSubmissionDecide @s2,'Revise',N'אדמין א',N'אפשר להוסיף עוד משפט?';
EXEC dbo.usp_ResubmitMission @g2,@s2,N'טיוטה משופרת';
SET @ok=(SELECT CASE WHEN Status='PendingApproval' AND Attempt=2 AND PayloadText=N'טיוטה משופרת' THEN 1 ELSE 0 END FROM dbo.MissionSubmissions WHERE SubmissionId=@s2);
EXEC #check N'החזרה לתיקון מאפשרת הגשה מחודשת', @ok;
SET @ok=(SELECT CASE WHEN EXISTS(SELECT 1 FROM dbo.MissionSubmissionReviews WHERE SubmissionId=@s2 AND Decision='Resubmit' AND Snapshot=N'טיוטה') THEN 1 ELSE 0 END);
EXEC #check N'התוכן הקודם נשמר בהיסטוריה', @ok;
EXEC dbo.usp_AdminSubmissionDecide @s2,'Reject',N'אדמין א';
SET @ok=(SELECT CASE WHEN Status='Rejected' AND NOT EXISTS(SELECT 1 FROM dbo.PointTransactions WHERE GuestId=@g2) THEN 1 ELSE 0 END FROM dbo.MissionSubmissions WHERE SubmissionId=@s2);
EXEC #check N'דחייה לא מזכה', @ok;

/* ---------- משימה אוטומטית ---------- */
DECLARE @auto TABLE(GuestId INT, MissionId INT, Amount INT);
INSERT @auto EXEC dbo.usp_PointsGrantAuto 'GameFinished',@g1;
INSERT @auto EXEC dbo.usp_PointsGrantAuto 'GameFinished',@g1;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 THEN 1 ELSE 0 END FROM dbo.PointTransactions WHERE GuestId=@g1 AND SourceType='AutoMission' AND SourceId=@m3);
EXEC #check N'משימה אוטומטית מזכה פעם אחת', @ok;
SET @ok=(SELECT CASE WHEN Balance=210 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'יתרה אחרי משימה אוטומטית', @ok;

/* ---------- אין יתרה שלילית ---------- */
EXEC dbo.usp_AdminPointsGrant @g1,'Adjust',-1000,N'בדיקה',N'אדמין א','admin:t-neg';
SET @ok=(SELECT CASE WHEN Balance=210 AND NOT EXISTS(SELECT 1 FROM dbo.PointTransactions WHERE IdempotencyKey='admin:t-neg') THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'חיוב מעבר ליתרה נחסם', @ok;
EXEC dbo.usp_AdminPointsGrant @g1,'Adjust',-10,NULL,N'אדמין א','admin:t-noreason';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.PointTransactions WHERE IdempotencyKey='admin:t-noreason') THEN 1 ELSE 0 END);
EXEC #check N'תיקון בלי סיבה נחסם', @ok;
EXEC dbo.usp_AdminPointsGrant @g1,'Adjust',-10,N'תיקון טעות',N'אדמין א','admin:t-adj';
EXEC dbo.usp_AdminPointsGrant @g1,'Adjust',-10,N'תיקון טעות',N'אדמין א','admin:t-adj';
SET @ok=(SELECT CASE WHEN Balance=200 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'תיקון עם אותו מפתח פעם אחת', @ok;

/* ---------- ביטול בתנועה נגדית ---------- */
DECLARE @t INT=(SELECT TxnId FROM dbo.PointTransactions WHERE GuestId=@g1 AND SourceType='Submission' AND SourceId=@s1 AND Type='MissionReward');
EXEC dbo.usp_AdminPointsReverse @t,N'אושר בטעות',N'אדמין א';
EXEC dbo.usp_AdminPointsReverse @t,N'אושר בטעות',N'אדמין א';
SET @ok=(SELECT CASE WHEN Balance=150 AND (SELECT COUNT(*) FROM dbo.PointTransactions WHERE ReversalOfId=@t)=1 THEN 1 ELSE 0 END FROM dbo.PointWallets WHERE GuestId=@g1);
EXEC #check N'ביטול תנועה פעם אחת, בלי מחיקה', @ok;

/* ---------- יעד: רק צבירה מפעילות ---------- */
SET @ok=(SELECT CASE WHEN SUM(Amount)=160 THEN 1 ELSE 0 END FROM dbo.PointTransactions WHERE GuestId=@g1 AND CountsTowardGoal=1);
EXEC #check N'תיקונים לא נספרים ביעד, ביטול מוריד ממנו', @ok;
SET @ok=(SELECT CASE WHEN w.Balance=(SELECT SUM(Amount) FROM dbo.PointTransactions t WHERE t.GuestId=w.GuestId) THEN 1 ELSE 0 END FROM dbo.PointWallets w WHERE w.GuestId=@g1);
EXEC #check N'היתרה = סכום התנועות', @ok;

/* ---------- משתמשי בדיקה מוחרגים מהדשבורד ---------- */
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@g1 AND IsTest=0) THEN 1 ELSE 0 END);
EXEC #check N'מוזמני הבדיקה מסומנים IsTest', @ok;

/* ---------- דגל כבוי ---------- */
UPDATE dbo.Settings SET SettingValue=N'0' WHERE SettingKey='MissionsEnabled';
EXEC dbo.usp_SubmitMission @g2,@m2,'k-200';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MissionSubmissions WHERE GuestId=@g2 AND MissionId=@m2) THEN 1 ELSE 0 END);
EXEC #check N'דגל כבוי: אין הגשות', @ok;
UPDATE dbo.Settings SET SettingValue=N'1' WHERE SettingKey='MissionsEnabled';

/* ---------- חלון מושהה ---------- */
UPDATE dbo.Settings SET SettingValue=CONCAT(N'[{"from":"',CONVERT(NVARCHAR(30),DATEADD(HOUR,-1,SYSUTCDATETIME()),127),N'Z","to":"',CONVERT(NVARCHAR(30),DATEADD(HOUR,1,SYSUTCDATETIME()),127),N'Z"}]')
WHERE SettingKey='PointsPausedWindows';
EXEC dbo.usp_SubmitMission @g2,@m2,'k-201';
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MissionSubmissions WHERE GuestId=@g2 AND MissionId=@m2) AND dbo.fn_PointsPaused()=1 THEN 1 ELSE 0 END);
EXEC #check N'בחלון מושהה אי אפשר להגיש', @ok;
UPDATE dbo.Settings SET SettingValue=NULL WHERE SettingKey='PointsPausedWindows';
GO
/* ---------- ניקוי ---------- */
EXEC dbo.usp_AdminResetTestData N'בדיקה';
DECLARE @f INT=(SELECT v FROM #ctx WHERE k='fam');
DELETE dbo.Missions WHERE MissionId IN (SELECT v FROM #ctx WHERE k LIKE 'm%');
DELETE dbo.Guests WHERE FamilyId=@f;
DELETE dbo.Families WHERE FamilyId IN (@f,(SELECT v FROM #ctx WHERE k='fam2'));
UPDATE dbo.Missions SET IsActive=1 WHERE MissionId IN (SELECT MissionId FROM #activeMissions);
DELETE dbo.AdminAudit WHERE Actor IN (N'בדיקה',N'אדמין א',N'אדמין ב');
UPDATE dbo.Settings SET SettingValue=(SELECT s FROM #ctx WHERE k='flagP') WHERE SettingKey='PointsEnabled';
UPDATE dbo.Settings SET SettingValue=(SELECT s FROM #ctx WHERE k='flagM') WHERE SettingKey='MissionsEnabled';
UPDATE dbo.Settings SET SettingValue=(SELECT s FROM #ctx WHERE k='paused') WHERE SettingKey='PointsPausedWindows';
DECLARE @fail INT=(SELECT COUNT(*) FROM #r WHERE Ok=0), @all INT=(SELECT COUNT(*) FROM #r);
PRINT CONCAT(N'---- ', @all-@fail, N'/', @all, N' עברו');
IF @fail>0 RAISERROR(N'יש בדיקות שנכשלו',16,1);
GO
