-- בדיקות קבלה לפיד המשפחתי (026): מה שמגיע למוזמנים, ומה שאסור שיגיע. משפחה ומוזמן בדיקה, ניקוי בסוף.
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
INSERT dbo.Families(Name,SortOrder) VALUES(N'__בדיקת פיד',999);
DECLARE @f INT=SCOPE_IDENTITY();
INSERT #ctx(k,v) VALUES('fam',@f);
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'פ בודק','ZZPFD001',1); INSERT #ctx(k,v) VALUES('g1',SCOPE_IDENTITY());
DECLARE @m TABLE(Status VARCHAR(20), Field VARCHAR(30), MissionId INT);
DECLARE @j NVARCHAR(MAX)=N'{"title":"__ברכה לפיד","points":5,"kind":"Manual","inputType":"ShortText","maxPerParticipant":10,"isActive":true}';
INSERT @m EXEC dbo.usp_AdminSaveMission @j,N'בדיקה';
INSERT #ctx(k,v) SELECT 'm', MissionId FROM @m;
GO
DECLARE @g INT=(SELECT v FROM #ctx WHERE k='g1'), @m INT=(SELECT v FROM #ctx WHERE k='m'), @ok BIT;
DECLARE @x TABLE(Status VARCHAR(20));
-- ארבע הגשות: פיד, פרטי, ממתין, ופיד מתוזמן לעתיד
EXEC dbo.usp_SubmitMission @g,@m,'fd-1',N'לפיד';
DECLARE @s1 INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE IdempotencyKey='fd-1');
EXEC dbo.usp_AdminSubmissionDecide @s1,'Approve',N'בדיקה',NULL,0,'Family';
EXEC dbo.usp_SubmitMission @g,@m,'fd-2',N'פרטי';
DECLARE @s2 INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE IdempotencyKey='fd-2');
EXEC dbo.usp_AdminSubmissionDecide @s2,'Approve',N'בדיקה';
EXEC dbo.usp_SubmitMission @g,@m,'fd-4',N'מתוזמן';
DECLARE @s4 INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE IdempotencyKey='fd-4');
EXEC dbo.usp_AdminSubmissionDecide @s4,'Approve',N'בדיקה';
DECLARE @later NVARCHAR(40)=CONVERT(NVARCHAR(30),DATEADD(HOUR,2,SYSUTCDATETIME()),127)+N'Z';
EXEC dbo.usp_AdminSubmissionPublish @s4,'Family',@later,N'בדיקה';
-- אחרונה: נשארת ממתינה (כשיש הגשה פתוחה אי אפשר להגיש עוד לאותה משימה)
EXEC dbo.usp_SubmitMission @g,@m,'fd-3',N'ממתין';
DECLARE @s3 INT=(SELECT SubmissionId FROM dbo.MissionSubmissions WHERE IdempotencyKey='fd-3');

CREATE TABLE #feed(SubmissionId INT, GuestName NVARCHAR(100), FamilyName NVARCHAR(100), MissionTitle NVARCHAR(120), InputType VARCHAR(20),
  PayloadText NVARCHAR(2000), MediaKind VARCHAR(10), PublishedAt DATETIME2, Total INT);
INSERT #feed EXEC dbo.usp_GetFamilyFeed 0, 50;
SET @ok=(SELECT CASE WHEN EXISTS(SELECT 1 FROM #feed WHERE SubmissionId=@s1) THEN 1 ELSE 0 END);
EXEC #check N'מאושר ופורסם לפיד: מופיע', @ok;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM #feed WHERE SubmissionId IN (@s2,@s3)) THEN 1 ELSE 0 END);
EXEC #check N'פרטי או ממתין לאישור: לא מופיע', @ok;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM #feed WHERE SubmissionId=@s4) THEN 1 ELSE 0 END);
EXEC #check N'מתוזמן לעתיד: לא מופיע לפני הזמן', @ok;
EXEC dbo.usp_AdminSubmissionPublish @s1,'Screen',NULL,N'בדיקה';
DELETE #feed;
INSERT #feed EXEC dbo.usp_GetFamilyFeed 0, 50;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM #feed WHERE SubmissionId=@s1) THEN 1 ELSE 0 END);
EXEC #check N'הועבר למסך (לא לפיד): נעלם מהפיד', @ok;
DROP TABLE #feed;
GO
DECLARE @f INT=(SELECT v FROM #ctx WHERE k='fam');
EXEC dbo.usp_AdminResetTestData N'בדיקה';
DELETE dbo.Missions WHERE MissionId=(SELECT v FROM #ctx WHERE k='m');
DELETE dbo.Guests WHERE FamilyId=@f;
DELETE dbo.Families WHERE FamilyId=@f;
DELETE dbo.AdminAudit WHERE Actor=N'בדיקה';
UPDATE t SET SettingValue=c.s FROM dbo.Settings t JOIN #ctx c ON c.k=CONCAT('set:',t.SettingKey);
DECLARE @fail INT=(SELECT COUNT(*) FROM #r WHERE Ok=0), @all INT=(SELECT COUNT(*) FROM #r);
PRINT CONCAT(N'---- ', @all-@fail, N'/', @all, N' עברו');
IF @fail>0 RAISERROR(N'יש בדיקות שנכשלו',16,1);
GO
