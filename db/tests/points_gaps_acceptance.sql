-- בדיקות קבלה להשלמות (030): התראה על משימה חדשה, משימה אוטומטית "ענה נכון", ופרסום מתוזמן עם מילישניות.
-- משפחה ומוזמן בדיקה, קהל המשימות רק המוזמן הזה, ניקוי בסוף.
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
INSERT #ctx(k,s) SELECT CONCAT('set:',SettingKey), SettingValue FROM dbo.Settings WHERE SettingKey IN ('PointsEnabled','MissionsEnabled','PointsPausedWindows');
UPDATE dbo.Settings SET SettingValue=N'1' WHERE SettingKey IN ('PointsEnabled','MissionsEnabled');
UPDATE dbo.Settings SET SettingValue=NULL WHERE SettingKey='PointsPausedWindows';
INSERT dbo.Families(Name,SortOrder) VALUES(N'__בדיקת השלמות',999);
DECLARE @f INT=SCOPE_IDENTITY();
INSERT #ctx(k,v) VALUES('fam',@f);
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'ה בודק','ZZGAP001',1); INSERT #ctx(k,v) VALUES('g1',SCOPE_IDENTITY());
GO
DECLARE @g INT=(SELECT v FROM #ctx WHERE k='g1'), @ok BIT, @n INT;
DECLARE @m TABLE(Status VARCHAR(20), Field VARCHAR(30), MissionId INT);
DECLARE @a TABLE(Announced INT);
-- 1) משימה פעילה חדשה: התראה אחת, ובקריאה שנייה כלום
DECLARE @j NVARCHAR(MAX)=CONCAT(N'{"title":"__משימה חדשה","points":20,"kind":"Manual","inputType":"ShortText","isActive":true,"guestIds":[',@g,N']}');
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
DECLARE @m1 INT=(SELECT MissionId FROM @m); DELETE @m; INSERT #ctx(k,v) VALUES('m1',@m1);
INSERT @a EXEC dbo.usp_PointsAnnounceMissions;
SET @n=(SELECT COUNT(*) FROM dbo.Notifications WHERE GuestId=@g AND Type='MissionNew' AND Link=CONCAT(N'/missions/',@m1));
EXEC #check N'משימה חדשה ופעילה: המוזמן מקבל התראה', @ok=@n;
DELETE @a; INSERT @a EXEC dbo.usp_PointsAnnounceMissions;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 THEN 1 ELSE 0 END FROM dbo.Notifications WHERE GuestId=@g AND Type='MissionNew' AND Link=CONCAT(N'/missions/',@m1));
EXEC #check N'קריאה שנייה: לא נשלחת התראה כפולה', @ok;
-- 2) משימה כבויה לא מודיעה, ואחרי הדלקה כן
SET @j=CONCAT(N'{"title":"__כבויה","points":5,"kind":"Manual","inputType":"ShortText","isActive":false,"guestIds":[',@g,N']}');
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
DECLARE @m2 INT=(SELECT MissionId FROM @m); DELETE @m; INSERT #ctx(k,v) VALUES('m2',@m2);
DELETE @a; INSERT @a EXEC dbo.usp_PointsAnnounceMissions;
SET @ok=(SELECT CASE WHEN COUNT(*)=0 THEN 1 ELSE 0 END FROM dbo.Notifications WHERE GuestId=@g AND Link=CONCAT(N'/missions/',@m2));
EXEC #check N'משימה כבויה: אין התראה', @ok;
UPDATE dbo.Missions SET IsActive=1 WHERE MissionId=@m2;
DELETE @a; INSERT @a EXEC dbo.usp_PointsAnnounceMissions;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 THEN 1 ELSE 0 END FROM dbo.Notifications WHERE GuestId=@g AND Link=CONCAT(N'/missions/',@m2));
EXEC #check N'אחרי הדלקה: התראה אחת', @ok;
-- 3) שעת פתיחה בעתיד: לא מודיעה עד שהגיעה
DECLARE @later NVARCHAR(40)=CONVERT(NVARCHAR(30),DATEADD(HOUR,1,SYSUTCDATETIME()),127)+N'Z';
SET @j=CONCAT(N'{"title":"__בעתיד","points":5,"kind":"Manual","inputType":"ShortText","isActive":true,"opensAt":"',@later,N'","guestIds":[',@g,N']}');
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
DECLARE @m3 INT=(SELECT MissionId FROM @m); DELETE @m; INSERT #ctx(k,v) VALUES('m3',@m3);
DELETE @a; INSERT @a EXEC dbo.usp_PointsAnnounceMissions;
SET @ok=(SELECT CASE WHEN COUNT(*)=0 THEN 1 ELSE 0 END FROM dbo.Notifications WHERE GuestId=@g AND Link=CONCAT(N'/missions/',@m3));
EXEC #check N'נפתחת בעוד שעה: עוד אין התראה', @ok;
UPDATE dbo.Missions SET OpensAt=DATEADD(MINUTE,-1,SYSUTCDATETIME()) WHERE MissionId=@m3;
DELETE @a; INSERT @a EXEC dbo.usp_PointsAnnounceMissions;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 THEN 1 ELSE 0 END FROM dbo.Notifications WHERE GuestId=@g AND Link=CONCAT(N'/missions/',@m3));
EXEC #check N'השעה הגיעה: התראה', @ok;
-- 4) "ענה נכון": נשמרת, ומוענקת פעם אחת
SET @j=CONCAT(N'{"title":"__ענה נכון","points":30,"kind":"Auto","autoEvent":"CorrectAnswer","isActive":true,"guestIds":[',@g,N']}');
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
DECLARE @m4 INT=(SELECT MissionId FROM @m WHERE Status='OK'); DELETE @m; INSERT #ctx(k,v) VALUES('m4',@m4);
SET @ok=(SELECT CASE WHEN @m4 IS NOT NULL THEN 1 ELSE 0 END);
EXEC #check N'משימה אוטומטית CorrectAnswer נשמרת', @ok;
SET @ok=(SELECT CASE WHEN AnnouncedAt IS NULL THEN 1 ELSE 0 END FROM dbo.Missions WHERE MissionId=@m4);
EXEC #check N'משימה אוטומטית: בלי התראת "משימה חדשה"', @ok;
DECLARE @x TABLE(GuestId INT, MissionId INT, Amount INT);
INSERT @x EXEC dbo.usp_PointsGrantAuto 'CorrectAnswer', @g;
INSERT @x EXEC dbo.usp_PointsGrantAuto 'CorrectAnswer', @g;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 AND SUM(Amount)=30 THEN 1 ELSE 0 END FROM dbo.PointTransactions WHERE GuestId=@g AND SourceType='AutoMission' AND SourceId=@m4);
EXEC #check N'תשובה נכונה פעמיים: 30 נקודות פעם אחת', @ok;
GO
-- 5) רשת הביטחון: מי שענה נכון (גם בטלפון כשר) ולא קיבל, מקבל מה־sync
DECLARE @g INT=(SELECT v FROM #ctx WHERE k='g1'), @m4 INT=(SELECT v FROM #ctx WHERE k='m4'), @ok BIT;
DECLARE @x TABLE(GuestId INT, MissionId INT, Amount INT);
DELETE dbo.PointTransactions WHERE GuestId=@g AND SourceId=@m4 AND SourceType='AutoMission';
UPDATE dbo.PointWallets SET Balance=0, Reserved=0 WHERE GuestId=@g;
INSERT @x EXEC dbo.usp_PointsSyncAuto;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM @x WHERE GuestId=@g) THEN 1 ELSE 0 END);
EXEC #check N'בלי תשובה נכונה: ה־sync לא מעניק', @ok;
INSERT dbo.Attempts(GuestId,Total) VALUES(@g,1);
INSERT dbo.AttemptQuestions(AttemptId,Position,QuestionId,ServedAt,AnsweredAt,IsCorrect)
  SELECT SCOPE_IDENTITY(),1,(SELECT TOP 1 QuestionId FROM dbo.Questions),SYSUTCDATETIME(),SYSUTCDATETIME(),1;
DELETE @x; INSERT @x EXEC dbo.usp_PointsSyncAuto;
SET @ok=(SELECT CASE WHEN EXISTS(SELECT 1 FROM @x WHERE GuestId=@g AND MissionId=@m4 AND Amount=30) THEN 1 ELSE 0 END);
EXEC #check N'ענה נכון ולא קיבל: ה־sync מעניק', @ok;
GO
-- 6) פרסום מתוזמן עם מילישניות (כמו toISOString בדפדפן)
DECLARE @g INT=(SELECT v FROM #ctx WHERE k='g1'), @m1 INT=(SELECT v FROM #ctx WHERE k='m1'), @ok BIT;
EXEC dbo.usp_SubmitMission @g,@m1,'gap-1',N'שלום';
DECLARE @s INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE IdempotencyKey='gap-1');
EXEC dbo.usp_AdminSubmissionDecide @s,'Approve',N'בדיקה';
DECLARE @at DATETIME2=DATEADD(HOUR,3,SYSUTCDATETIME());
DECLARE @iso NVARCHAR(40)=CONCAT(CONVERT(NVARCHAR(19),@at,126),N'.123Z');
EXEC dbo.usp_AdminSubmissionPublish @s,'Family',@iso,N'בדיקה';
SET @ok=(SELECT CASE WHEN Visibility='Family' AND ABS(DATEDIFF(SECOND,PublishedAt,@at))<=1 THEN 1 ELSE 0 END FROM dbo.MissionSubmissions WHERE SubmissionId=@s);
EXEC #check N'פרסום מתוזמן (ISO עם מילישניות): השעה נשמרת', @ok;
GO
DECLARE @f INT=(SELECT v FROM #ctx WHERE k='fam'), @g INT=(SELECT v FROM #ctx WHERE k='g1');
EXEC dbo.usp_AdminResetTestData N'בדיקה';
DELETE dbo.Attempts WHERE GuestId=@g;
DELETE dbo.Notifications WHERE GuestId=@g;
DELETE dbo.Missions WHERE MissionId IN (SELECT v FROM #ctx WHERE k IN ('m1','m2','m3','m4'));
DELETE dbo.Guests WHERE FamilyId=@f;
DELETE dbo.Families WHERE FamilyId=@f;
DELETE dbo.AdminAudit WHERE Actor=N'בדיקה';
UPDATE t SET SettingValue=c.s FROM dbo.Settings t JOIN #ctx c ON c.k=CONCAT('set:',t.SettingKey);
DECLARE @fail INT=(SELECT COUNT(*) FROM #r WHERE Ok=0), @all INT=(SELECT COUNT(*) FROM #r);
PRINT CONCAT(N'---- ', @all-@fail, N'/', @all, N' עברו');
IF @fail>0 RAISERROR(N'יש בדיקות שנכשלו',16,1);
GO
