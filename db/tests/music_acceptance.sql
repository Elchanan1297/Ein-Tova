-- בדיקות קבלה לגמר המוזיקלי (029). רץ על מסד פיתוח, יוצר משפחה, מוזמני בדיקה (IsTest=1) ושתי שאלות שמע, ומנקה בסוף.
-- לא נוגע בשאלות, תשובות וניסיונות קיימים (בודק בסוף שהם זהים). ההגדרות ומצב הגמר חוזרים למצבם.
-- הרצה: sqlcmd -S ... -d EinTova -I -f 65001 -i db\tests\music_acceptance.sql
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
/* ---------- הכנה: תמונת מצב של התוכן הקיים ---------- */
INSERT #ctx(k,v) SELECT 'qCount',COUNT(*) FROM dbo.Questions;
INSERT #ctx(k,v) SELECT 'qSum',CHECKSUM_AGG(BINARY_CHECKSUM(QuestionId,SortOrder,Body,ImageUrl,Fact,TimeLimitSec,IsActive)) FROM dbo.Questions;
INSERT #ctx(k,v) SELECT 'oSum',CHECKSUM_AGG(BINARY_CHECKSUM(OptionId,QuestionId,Body,IsCorrect,SortOrder)) FROM dbo.Options;
INSERT #ctx(k,v) SELECT 'aCount',COUNT(*) FROM dbo.Attempts;
INSERT #ctx(k,v) SELECT 'aqSum',CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.AttemptQuestions;
INSERT #ctx(k,v) SELECT 'effCount',dbo.fn_EffectiveQuestionCount();
INSERT #ctx(k,v) SELECT 'audit',ISNULL(MAX(AuditId),0) FROM dbo.AdminAudit;
INSERT #ctx(k,s) SELECT 'set_'+SettingKey,SettingValue FROM dbo.Settings
  WHERE SettingKey IN ('MusicEnabled','MusicDefaultMultiplier','MusicIvrExtraSec','GameMode');

UPDATE dbo.Settings SET SettingValue=N'Always' WHERE SettingKey='GameMode';
EXEC dbo.usp_AdminSaveMusicSettings 0, 2, 10;

INSERT dbo.Families(Name,SortOrder) VALUES(N'__בדיקת גמר',999);
DECLARE @f INT=SCOPE_IDENTITY();
INSERT #ctx(k,v) VALUES('fam',@f);
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'בודק גמר 1','ZZMUS001',1); INSERT #ctx(k,v) VALUES('g1',SCOPE_IDENTITY());
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'בודק גמר 2','ZZMUS002',1); INSERT #ctx(k,v) VALUES('g2',SCOPE_IDENTITY());
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'בודק גמר 3','ZZMUS003',1); INSERT #ctx(k,v) VALUES('g3',SCOPE_IDENTITY());
INSERT dbo.Guests(FamilyId,FullName,Code,IsTest) VALUES(@f,N'בודק גמר 4','ZZMUS004',1); INSERT #ctx(k,v) VALUES('g4',SCOPE_IDENTITY());
GO
/* ---------- שאלות שמע ---------- */
DECLARE @ok BIT, @j NVARCHAR(MAX);
DECLARE @s TABLE(n INT IDENTITY, Status VARCHAR(20), Field VARCHAR(30), QuestionId INT);

SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.Questions WHERE Kind<>'Choice') THEN 1 ELSE 0 END);
EXEC #check N'כל השאלות הקיימות נשארו Choice', @ok;

SET @j=N'{"kind":"Audio","body":"__בלי קובץ","options":[{"body":"א","isCorrect":true},{"body":"ב"}]}';
INSERT @s(Status,Field,QuestionId) EXEC dbo.usp_AdminSaveQuestion @j;
SET @ok=(SELECT CASE WHEN Status='BadValue' AND Field='audioUrl' THEN 1 ELSE 0 END FROM @s WHERE n=1);
EXEC #check N'שאלת שמע בלי קובץ נדחית', @ok;

SET @j=N'{"kind":"Audio","body":"__מזהים את המנגינה 1","fact":"הסבר","timeLimitSec":20,
  "audio":{"audioUrl":"/media/audio/test1.mp3","clipStartSec":12.5,"clipLenSec":15,"openAfterSec":5,"isFinale":true},
  "options":[{"body":"נכון","isCorrect":true},{"body":"לא 1"},{"body":"לא 2"},{"body":"לא 3"}]}';
INSERT @s(Status,Field,QuestionId) EXEC dbo.usp_AdminSaveQuestion @j;
SET @j=N'{"kind":"Audio","body":"__מזהים את המנגינה 2",
  "audio":{"audioUrl":"/media/audio/test2.mp3","clipLenSec":10,"openAfterSec":0,"multiplier":3,"revealLenSec":60,"isFinale":true},
  "options":[{"body":"נכון","isCorrect":true},{"body":"לא"}]}';
INSERT @s(Status,Field,QuestionId) EXEC dbo.usp_AdminSaveQuestion @j;
INSERT #ctx(k,v) SELECT 'q1',QuestionId FROM @s WHERE n=2;
INSERT #ctx(k,v) SELECT 'q2',QuestionId FROM @s WHERE n=3;
SET @ok=(SELECT CASE WHEN COUNT(*)=2 THEN 1 ELSE 0 END FROM @s WHERE n IN (2,3) AND Status='OK');
EXEC #check N'שתי שאלות שמע נשמרו', @ok;

DECLARE @q1 INT=(SELECT v FROM #ctx WHERE k='q1'), @q2 INT=(SELECT v FROM #ctx WHERE k='q2');
SET @ok=(SELECT CASE WHEN (SELECT COUNT(*) FROM dbo.QuestionAudio WHERE IsFinale=1)=1
  AND EXISTS(SELECT 1 FROM dbo.QuestionAudio WHERE QuestionId=@q2 AND IsFinale=1) THEN 1 ELSE 0 END);
EXEC #check N'רק שאלת סיום אחת (האחרונה שסומנה)', @ok;

SET @ok=(SELECT CASE WHEN dbo.fn_EffectiveQuestionCount()=(SELECT v FROM #ctx WHERE k='effCount') THEN 1 ELSE 0 END);
EXEC #check N'מספר השאלות במשחק הרגיל לא השתנה', @ok;

-- עדכון בלי kind שומר את הסוג
SET @j=CONCAT(N'{"questionId":',@q2,N',"body":"__מזהים את המנגינה 2",
  "audio":{"audioUrl":"/media/audio/test2.mp3","clipLenSec":10,"openAfterSec":0,"multiplier":3,"revealLenSec":60,"isFinale":true},
  "options":[{"optionId":',(SELECT MIN(OptionId) FROM dbo.Options WHERE QuestionId=@q2),N',"body":"נכון","isCorrect":true},{"optionId":',(SELECT MAX(OptionId) FROM dbo.Options WHERE QuestionId=@q2),N',"body":"לא"}]}');
INSERT @s(Status,Field,QuestionId) EXEC dbo.usp_AdminSaveQuestion @j;
SET @ok=(SELECT CASE WHEN (SELECT Status FROM @s WHERE n=4)='OK' AND (SELECT Kind FROM dbo.Questions WHERE QuestionId=@q2)='Audio' THEN 1 ELSE 0 END);
EXEC #check N'עדכון בלי kind שומר את סוג השאלה', @ok;
GO
/* ---------- המשחק הרגיל לא מקבל שאלות שמע ---------- */
DECLARE @g1 INT=(SELECT v FROM #ctx WHERE k='g1'), @ok BIT;
DECLARE @st TABLE(Status VARCHAR(20), AttemptId INT, Total INT);
INSERT @st EXEC dbo.usp_StartAttempt @g1;
SET @ok=(SELECT CASE WHEN (SELECT TOP 1 Status FROM @st) IN ('OK','NoQuestions')
  AND NOT EXISTS(SELECT 1 FROM dbo.AttemptQuestions aq JOIN dbo.Attempts a ON a.AttemptId=aq.AttemptId
                 JOIN dbo.Questions q ON q.QuestionId=aq.QuestionId WHERE a.GuestId=@g1 AND q.Kind='Audio') THEN 1 ELSE 0 END);
EXEC #check N'ניסיון במשחק הרגיל בלי שאלות שמע', @ok;
UPDATE dbo.Attempts SET Score=3, FinishedAt=SYSUTCDATETIME() WHERE GuestId=@g1;   -- ניקוד רגיל לבדיקת הלוח
GO
/* ---------- מהלך שאלה ---------- */
DECLARE @g1 INT=(SELECT v FROM #ctx WHERE k='g1'), @g2 INT=(SELECT v FROM #ctx WHERE k='g2'),
  @g3 INT=(SELECT v FROM #ctx WHERE k='g3'), @g4 INT=(SELECT v FROM #ctx WHERE k='g4'),
  @q1 INT=(SELECT v FROM #ctx WHERE k='q1'), @q2 INT=(SELECT v FROM #ctx WHERE k='q2'), @ok BIT;
DECLARE @right1 INT=(SELECT OptionId FROM dbo.Options WHERE QuestionId=@q1 AND IsCorrect=1);
DECLARE @wrong1 INT=(SELECT MIN(OptionId) FROM dbo.Options WHERE QuestionId=@q1 AND IsCorrect=0);
DECLARE @right2 INT=(SELECT OptionId FROM dbo.Options WHERE QuestionId=@q2 AND IsCorrect=1);
DECLARE @a TABLE(n INT IDENTITY, Status VARCHAR(20), Seq INT);

INSERT @a(Status,Seq) EXEC dbo.usp_MusicAsk @q1;
SET @ok=(SELECT CASE WHEN (SELECT Status FROM @a WHERE n=1)='Disabled' AND (SELECT Phase FROM dbo.MusicLive)='Idle' THEN 1 ELSE 0 END);
EXEC #check N'גמר כבוי: אי אפשר להפעיל שאלה', @ok;

EXEC dbo.usp_AdminSaveMusicSettings 1, 2, 10;
INSERT @a(Status,Seq) EXEC dbo.usp_MusicAsk @q1;
SET @ok=(SELECT CASE WHEN (SELECT Status FROM @a WHERE n=2)='OK' AND Phase='Asking' AND QuestionId=@q1
  AND DATEDIFF(MILLISECOND,PhaseAt,OpensAt)=5000 AND DATEDIFF(SECOND,OpensAt,ClosesAt)=20 THEN 1 ELSE 0 END FROM dbo.MusicLive);
EXEC #check N'הפעלה: התשובות נפתחות אחרי 5 שניות, 20 שניות למענה', @ok;

EXEC dbo.usp_MusicSubmit @g1,@q1,@right1;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE GuestId=@g1) THEN 1 ELSE 0 END);
EXEC #check N'מענה לפני פתיחת התשובות נדחה', @ok;

EXEC dbo.usp_MusicHold 1;
SET @ok=(SELECT CASE WHEN OpensAt IS NULL AND HoldMs BETWEEN 1 AND 5000 THEN 1 ELSE 0 END FROM dbo.MusicLive);
EXEC #check N'השהיה לפני הפתיחה עוצרת את השעון', @ok;
EXEC dbo.usp_MusicHold 0;
SET @ok=(SELECT CASE WHEN OpensAt>SYSUTCDATETIME() AND HoldMs IS NULL AND DATEDIFF(SECOND,OpensAt,ClosesAt)=20 THEN 1 ELSE 0 END FROM dbo.MusicLive);
EXEC #check N'המשך: הפתיחה נדחית בהתאם', @ok;

-- מדמים שהתשובות נפתחו לפני שנייה
UPDATE dbo.MusicLive SET OpensAt=DATEADD(SECOND,-1,SYSUTCDATETIME()), ClosesAt=DATEADD(SECOND,19,SYSUTCDATETIME());
EXEC dbo.usp_MusicHold 1;
SET @ok=(SELECT CASE WHEN OpensAt IS NOT NULL THEN 1 ELSE 0 END FROM dbo.MusicLive);
EXEC #check N'אחרי הפתיחה אי אפשר לעצור את השעון', @ok;

EXEC dbo.usp_MusicSubmit @g1,@q1,@right1;
SET @ok=(SELECT CASE WHEN IsCorrect=1 AND Points=2 AND ResponseMs BETWEEN 900 AND 3000 AND ViaPhone=0 THEN 1 ELSE 0 END
  FROM dbo.MusicAnswers WHERE GuestId=@g1 AND QuestionId=@q1);
EXEC #check N'תשובה נכונה = מכפיל ברירת המחדל (2), זמן מרגע הפתיחה', @ok;

EXEC dbo.usp_MusicSubmit @g1,@q1,@wrong1;
SET @ok=(SELECT CASE WHEN COUNT(*)=1 AND MAX(OptionId)=@right1 AND SUM(Points)=2 THEN 1 ELSE 0 END FROM dbo.MusicAnswers WHERE GuestId=@g1);
EXEC #check N'מענה כפול נדחה, התשובה הראשונה נשארת', @ok;

EXEC dbo.usp_MusicSubmit @g2,@q1,@wrong1;
SET @ok=(SELECT CASE WHEN IsCorrect=0 AND Points=0 THEN 1 ELSE 0 END FROM dbo.MusicAnswers WHERE GuestId=@g2 AND QuestionId=@q1);
EXEC #check N'תשובה שגויה = 0', @ok;

EXEC dbo.usp_MusicSubmit @g3,@q1,@right2;
EXEC dbo.usp_MusicSubmit @g3,@q2,@right2;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE GuestId=@g3) THEN 1 ELSE 0 END);
EXEC #check N'תשובה של שאלה אחרת / שאלה שלא פעילה נדחית', @ok;

-- מדמים שהזמן נגמר לפני 5 שניות
UPDATE dbo.MusicLive SET ClosesAt=DATEADD(SECOND,-5,SYSUTCDATETIME());
EXEC dbo.usp_MusicSubmit @g3,@q1,@right1,0;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE GuestId=@g3) THEN 1 ELSE 0 END);
EXEC #check N'מענה באיחור באפליקציה נדחה', @ok;
EXEC dbo.usp_MusicSubmit @g3,@q1,@right1,1;
SET @ok=(SELECT CASE WHEN ViaPhone=1 AND Points=2 THEN 1 ELSE 0 END FROM dbo.MusicAnswers WHERE GuestId=@g3 AND QuestionId=@q1);
EXEC #check N'טלפון כשר מקבל זמן נוסף (10 שניות)', @ok;

DECLARE @rv TABLE(Status VARCHAR(20), Seq INT, QuestionId INT);
INSERT @rv EXEC dbo.usp_MusicReveal;
SET @ok=(SELECT CASE WHEN (SELECT Status FROM @rv)='OK' AND Phase='Revealed'
  AND EXISTS(SELECT 1 FROM dbo.MusicRevealed WHERE QuestionId=@q1) THEN 1 ELSE 0 END FROM dbo.MusicLive);
EXEC #check N'חשיפה', @ok;
EXEC dbo.usp_MusicSubmit @g4,@q1,@right1,1;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE GuestId=@g4) THEN 1 ELSE 0 END);
EXEC #check N'אחרי החשיפה אין מענה (גם בטלפון)', @ok;

INSERT @a(Status,Seq) EXEC dbo.usp_MusicAsk @q1;
SET @ok=(SELECT CASE WHEN (SELECT Status FROM @a WHERE n=3)='AlreadyRevealed' AND (SELECT Phase FROM dbo.MusicLive)='Revealed' THEN 1 ELSE 0 END);
EXEC #check N'שאלה שנחשפה לא מופעלת שוב', @ok;

-- שאלה 2: מכפיל 3, נפתחת מיד
INSERT @a(Status,Seq) EXEC dbo.usp_MusicAsk @q2;
EXEC dbo.usp_MusicSubmit @g1,@q2,@right2;
SET @ok=(SELECT CASE WHEN Points=3 THEN 1 ELSE 0 END FROM dbo.MusicAnswers WHERE GuestId=@g1 AND QuestionId=@q2);
EXEC #check N'מכפיל של השאלה (3)', @ok;
EXEC dbo.usp_MusicReveal;
GO
/* ---------- לוח התוצאות ---------- */
DECLARE @g1 INT=(SELECT v FROM #ctx WHERE k='g1'), @g2 INT=(SELECT v FROM #ctx WHERE k='g2'), @g3 INT=(SELECT v FROM #ctx WHERE k='g3'),
  @f INT=(SELECT v FROM #ctx WHERE k='fam'), @q2 INT=(SELECT v FROM #ctx WHERE k='q2'), @ok BIT;

SET @ok=(SELECT CASE WHEN GameScore=3 AND MusicScore=5 AND Score=8 THEN 1 ELSE 0 END FROM dbo.fn_PlayerStats() WHERE GuestId=@g1);
EXEC #check N'ניקוד שחקן = משחק רגיל + גמר (3+5)', @ok;
SET @ok=(SELECT CASE WHEN (SELECT Score FROM dbo.Attempts WHERE GuestId=@g1)=3 THEN 1 ELSE 0 END);
EXEC #check N'הניקוד של המשחק הרגיל לא השתנה', @ok;
SET @ok=(SELECT CASE WHEN TotalScore=10 AND Players=3 AND MusicScore=7 THEN 1 ELSE 0 END FROM dbo.fn_FamilyStandings() WHERE FamilyId=@f);
EXEC #check N'המשפחה: 10 נקודות, 3 שחקנים (כולל מי ששיחק רק בגמר)', @ok;

DECLARE @del TABLE(Status VARCHAR(20));
INSERT @del EXEC dbo.usp_AdminDeleteGuest @g2;
SET @ok=(SELECT CASE WHEN Status='InUse' AND EXISTS(SELECT 1 FROM dbo.Guests WHERE GuestId=@g2) THEN 1 ELSE 0 END FROM @del);
EXEC #check N'מוזמן שענה בגמר לא נמחק', @ok;
DELETE @del;
INSERT @del EXEC dbo.usp_AdminDeleteQuestion @q2;
SET @ok=(SELECT CASE WHEN Status='InUse' THEN 1 ELSE 0 END FROM @del);
EXEC #check N'שאלת גמר שנענתה לא נמחקת', @ok;

DECLARE @k TABLE(Status VARCHAR(20), Field VARCHAR(30), QuestionId INT);
DECLARE @j NVARCHAR(MAX)=CONCAT(N'{"questionId":',@q2,N',"kind":"Choice","body":"__x","options":[{"body":"א","isCorrect":true},{"body":"ב"}]}');
INSERT @k EXEC dbo.usp_AdminSaveQuestion @j;
SET @ok=(SELECT CASE WHEN Status='BadValue' AND Field='kind' AND (SELECT Kind FROM dbo.Questions WHERE QuestionId=@q2)='Audio' THEN 1 ELSE 0 END FROM @k);
EXEC #check N'שאלה שנענתה לא מחליפה סוג', @ok;

EXEC dbo.usp_MusicVoid @q2;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE QuestionId=@q2) AND NOT EXISTS(SELECT 1 FROM dbo.MusicRevealed WHERE QuestionId=@q2)
  AND (SELECT Score FROM dbo.fn_PlayerStats() WHERE GuestId=@g1)=5 AND (SELECT Phase FROM dbo.MusicLive)='Idle' THEN 1 ELSE 0 END);
EXEC #check N'ביטול שאלה מוחק רק את התשובות שלה', @ok;

EXEC dbo.usp_AdminResetAttempt @g3;
SET @ok=(SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE GuestId=@g3) AND EXISTS(SELECT 1 FROM dbo.MusicAnswers WHERE GuestId=@g1) THEN 1 ELSE 0 END);
EXEC #check N'איפוס מוזמן מוחק רק את התשובות שלו', @ok;

EXEC dbo.usp_MusicIntro;
EXEC dbo.usp_AdminSaveMusicSettings 0, 2, 10;
SET @ok=(SELECT CASE WHEN Phase='Idle' THEN 1 ELSE 0 END FROM dbo.MusicLive);
EXEC #check N'כיבוי הגמר מחזיר למצב Idle', @ok;
GO
/* ---------- ניקוי ---------- */
DECLARE @f INT=(SELECT v FROM #ctx WHERE k='fam');
DELETE dbo.MusicAnswers WHERE GuestId IN (SELECT GuestId FROM dbo.Guests WHERE FamilyId=@f);
DELETE dbo.MusicRevealed WHERE QuestionId IN (SELECT v FROM #ctx WHERE k IN ('q1','q2'));
DELETE dbo.Attempts WHERE GuestId IN (SELECT GuestId FROM dbo.Guests WHERE FamilyId=@f);
DELETE dbo.Questions WHERE QuestionId IN (SELECT v FROM #ctx WHERE k IN ('q1','q2')) OR Body=N'__בלי קובץ';
DELETE dbo.Guests WHERE FamilyId=@f;
DELETE dbo.Families WHERE FamilyId=@f;
UPDATE dbo.MusicLive SET Phase='Idle', QuestionId=NULL, PhaseAt=SYSUTCDATETIME(), OpensAt=NULL, ClosesAt=NULL, HoldMs=NULL, Seq=Seq+1;
UPDATE t SET SettingValue=c.s FROM dbo.Settings t JOIN #ctx c ON c.k='set_'+t.SettingKey;
DELETE dbo.AdminAudit WHERE AuditId>(SELECT v FROM #ctx WHERE k='audit');
GO
/* ---------- התוכן הקיים לא השתנה ---------- */
DECLARE @ok BIT=(SELECT CASE WHEN
      (SELECT COUNT(*) FROM dbo.Questions)=(SELECT v FROM #ctx WHERE k='qCount')
  AND ISNULL((SELECT CHECKSUM_AGG(BINARY_CHECKSUM(QuestionId,SortOrder,Body,ImageUrl,Fact,TimeLimitSec,IsActive)) FROM dbo.Questions),0)=ISNULL((SELECT v FROM #ctx WHERE k='qSum'),0)
  AND ISNULL((SELECT CHECKSUM_AGG(BINARY_CHECKSUM(OptionId,QuestionId,Body,IsCorrect,SortOrder)) FROM dbo.Options),0)=ISNULL((SELECT v FROM #ctx WHERE k='oSum'),0)
  AND (SELECT COUNT(*) FROM dbo.Attempts)=(SELECT v FROM #ctx WHERE k='aCount')
  AND ISNULL((SELECT CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dbo.AttemptQuestions),0)=ISNULL((SELECT v FROM #ctx WHERE k='aqSum'),0)
  AND dbo.fn_EffectiveQuestionCount()=(SELECT v FROM #ctx WHERE k='effCount')
  THEN 1 ELSE 0 END);
EXEC #check N'שאלות, תשובות וניסיונות קיימים זהים למה שהיה לפני הבדיקה', @ok;

DECLARE @fail INT=(SELECT COUNT(*) FROM #r WHERE Ok=0), @all INT=(SELECT COUNT(*) FROM #r);
PRINT CONCAT(N'---- ', @all-@fail, N'/', @all, N' עברו');
IF @fail>0 RAISERROR(N'יש בדיקות שנכשלו',16,1);
GO
