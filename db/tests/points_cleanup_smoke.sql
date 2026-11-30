-- בדיקה מהירה ל־028: הכול בתוך טרנזקציה שמתבטלת בסוף
SET QUOTED_IDENTIFIER ON; SET NOCOUNT ON;
BEGIN TRAN;
DECLARE @g INT=(SELECT TOP 1 GuestId FROM dbo.Guests ORDER BY GuestId);
DECLARE @m INT=(SELECT TOP 1 MissionId FROM dbo.Missions WHERE Points>0 ORDER BY MissionId);
DECLARE @st VARCHAR(20), @amt INT, @gg INT, @sid INT, @txn INT;

-- הגשה שאושרה ופורסמה לפיד, עם בונוס
INSERT dbo.MissionSubmissions(MissionId,GuestId,PayloadText,IdempotencyKey) VALUES(@m,@g,N'בדיקה','smoke-028-a');
SET @sid=SCOPE_IDENTITY();
EXEC dbo.usp_SubmissionApproveCore @sid,N'בדיקה',5,'Family',NULL,0,@st OUTPUT,@amt OUTPUT,@gg OUTPUT;
SELECT 'approved' AS Step, @st AS Status, @amt AS Amount, (SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g) AS Balance;
EXEC dbo.usp_AdminDeleteSubmission @sid, 1, N'בדיקה';
SELECT 'deleted' AS Step, (SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g) AS Balance,
  (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE SubmissionId=@sid) AS StillThere;
EXEC dbo.usp_AdminDeleteSubmission @sid, 1, N'בדיקה';   -- NotFound

-- הגשה שהנקודות שלה כבר נוצלו: Insufficient, ושום דבר לא נמחק. בלי ביטול נקודות: נמחקת
INSERT dbo.MissionSubmissions(MissionId,GuestId,PayloadText,IdempotencyKey) VALUES(@m,@g,N'בדיקה','smoke-028-b');
SET @sid=SCOPE_IDENTITY();
EXEC dbo.usp_SubmissionApproveCore @sid,N'בדיקה',0,'Private',NULL,0,@st OUTPUT,@amt OUTPUT,@gg OUTPUT;
DECLARE @spend INT=-(SELECT Balance FROM dbo.PointWallets WHERE GuestId=@g);
EXEC dbo.usp_PointsPost @g,'RewardPurchase',@spend,'Admin',NULL,'smoke-028-spend',0,N'בדיקה',NULL,NULL,@txn OUTPUT,@st OUTPUT;
EXEC dbo.usp_AdminDeleteSubmission @sid, 1, N'בדיקה';   -- Insufficient
SELECT 'insufficient' AS Step, (SELECT COUNT(*) FROM dbo.MissionSubmissions WHERE SubmissionId=@sid) AS StillThere;
EXEC dbo.usp_AdminDeleteSubmission @sid, 0, N'בדיקה';   -- OK, Reversed=0

-- איפוס מלא
EXEC dbo.usp_AdminResetPointsAll 'nope', N'בדיקה';       -- ConfirmRequired
EXEC dbo.usp_AdminResetPointsAll 'RESET', N'בדיקה';
SELECT (SELECT COUNT(*) FROM dbo.PointWallets) AS Wallets, (SELECT COUNT(*) FROM dbo.PointTransactions) AS Txns,
  (SELECT COUNT(*) FROM dbo.MissionSubmissions) AS Subs, (SELECT COUNT(*) FROM dbo.Missions) AS MissionsKept,
  (SELECT COUNT(*) FROM dbo.Auctions WHERE Status<>'Draft') AS AuctionsNotDraft;
ROLLBACK;
