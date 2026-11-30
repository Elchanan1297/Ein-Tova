-- עין טובה: ניהול נקודות. 1) מחיקת הגשה (גם אחרי אישור ופרסום), עם ביטול הנקודות שקיבלה.
-- 2) איפוס מלא של עולם הנקודות לכל המוזמנים (הקטלוג נשאר: משימות, חנות, מכירות, הגרלות, יעד).
-- בלי שינוי סכמה. בטוח להריץ שוב.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO

/* מחיקת הגשה בכל סטטוס. @ReversePoints=1: קודם מבטלים (תנועה נגדית) כל זיכוי שההגשה קיבלה,
   כדי שאי אפשר יהיה להגיש שוב ולקבל פעמיים. אם אין מספיק יתרה פנויה: Insufficient, ושום דבר לא נמחק.
   מחזיר: Status, GuestId, Reversed (כמה נקודות בוטלו), WasPublic (היה בפיד / במסך / באלבום), MediaKey (לקובץ) */
CREATE OR ALTER PROC dbo.usp_AdminDeleteSubmission @SubmissionId INT, @ReversePoints BIT=1, @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @g INT, @media VARCHAR(64), @vis VARCHAR(10), @title NVARCHAR(120);
  SELECT @g=s.GuestId, @media=s.MediaKey, @vis=s.Visibility, @title=m.Title
  FROM dbo.MissionSubmissions s JOIN dbo.Missions m ON m.MissionId=s.MissionId WHERE s.SubmissionId=@SubmissionId;
  IF @g IS NULL BEGIN SELECT 'NotFound' AS Status; RETURN; END

  DECLARE @reversed INT=0, @txnId INT, @amount INT, @counts BIT, @newTxn INT, @st VARCHAR(20), @k VARCHAR(100), @neg INT,
          @d NVARCHAR(300)=LEFT(CONCAT(N'ביטול: ההגשה ל"',@title,N'" נמחקה'),300);
  -- גם בתוך טרנזקציה חיצונית (בדיקות): נקודת שמירה, כדי שכישלון יבטל רק את מה שכאן
  DECLARE @outer INT=@@TRANCOUNT;
  IF @outer=0 BEGIN TRAN; ELSE SAVE TRAN DeleteSubmission;
  -- נעילת ההגשה עד הסוף (אישור במקביל יחכה)
  SELECT @vis=Visibility FROM dbo.MissionSubmissions WITH (UPDLOCK,ROWLOCK) WHERE SubmissionId=@SubmissionId;

  IF @ReversePoints=1
  BEGIN
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
      SELECT t.TxnId, t.Amount, t.CountsTowardGoal FROM dbo.PointTransactions t
      WHERE t.GuestId=@g AND t.SourceType='Submission' AND t.SourceId=@SubmissionId AND t.Amount>0
        AND NOT EXISTS(SELECT 1 FROM dbo.PointTransactions r WHERE r.ReversalOfId=t.TxnId);
    OPEN c;
    FETCH NEXT FROM c INTO @txnId, @amount, @counts;
    WHILE @@FETCH_STATUS=0
    BEGIN
      SET @k=CONCAT('reverse:',@txnId); SET @neg=-@amount;
      EXEC dbo.usp_PointsPost @g,'Reversal',@neg,'Txn',@txnId,@k,@counts,@d,@Admin,@txnId,@newTxn OUTPUT,@st OUTPUT;
      IF @st='Insufficient'
      BEGIN
        CLOSE c; DEALLOCATE c;
        IF @outer=0 ROLLBACK; ELSE ROLLBACK TRAN DeleteSubmission;
        SELECT 'Insufficient' AS Status, @g AS GuestId, 0 AS Reversed, CAST(0 AS BIT) AS WasPublic, CAST(NULL AS VARCHAR(64)) AS MediaKey;
        RETURN;
      END
      IF @st='OK' SET @reversed+=@amount;
      FETCH NEXT FROM c INTO @txnId, @amount, @counts;
    END
    CLOSE c; DEALLOCATE c;
  END

  DELETE dbo.ContentPublications WHERE SubmissionId=@SubmissionId;
  DELETE dbo.MissionSubmissionReviews WHERE SubmissionId=@SubmissionId;
  DELETE dbo.MissionSubmissions WHERE SubmissionId=@SubmissionId;
  INSERT dbo.AdminAudit(Action,Details,Actor)
  VALUES('DeleteSubmission',CONCAT(N'SubmissionId=',@SubmissionId,N' GuestId=',@g,N' Reversed=',@reversed),@Admin);
  IF @outer=0 COMMIT;
  SELECT 'OK' AS Status, @g AS GuestId, @reversed AS Reversed, CAST(CASE WHEN @vis<>'Private' THEN 1 ELSE 0 END AS BIT) AS WasPublic, @media AS MediaKey;
END
GO

/* איפוס מלא של עולם הנקודות לכל המוזמנים: ארנקים, תנועות, הגשות, התראות, מימושים, מתנות, הצעות, כרטיסים והגרלות.
   הקטלוג נשאר. מכירות והגרלות חוזרות לטיוטה, אבני דרך ביעד חוזרות ל"לא הושגו", המלאי בחנות חוזר.
   @Confirm חייב להיות 'RESET'. סט שני: MediaKey של קבצי ההגשות למחיקה מהאחסון */
CREATE OR ALTER PROC dbo.usp_AdminResetPointsAll @Confirm VARCHAR(10), @Admin NVARCHAR(50)=NULL AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISNULL(@Confirm,'')<>'RESET' BEGIN SELECT 'ConfirmRequired' AS Status; RETURN; END
  DECLARE @files TABLE(MediaKey VARCHAR(64));
  INSERT @files SELECT DISTINCT MediaKey FROM dbo.MissionSubmissions WHERE MediaKey IS NOT NULL;
  DECLARE @subs INT, @txns INT, @wallets INT=(SELECT COUNT(*) FROM dbo.PointWallets);

  BEGIN TRAN;
  -- הגשות
  DELETE dbo.ContentPublications;
  DELETE dbo.MissionSubmissionReviews;
  DELETE dbo.MissionSubmissions;
  SET @subs=@@ROWCOUNT;
  DELETE dbo.Notifications;
  -- חנות: המלאי חוזר
  UPDATE r SET Stock=r.Stock+x.n, UpdatedAt=SYSUTCDATETIME() FROM dbo.Rewards r
    JOIN (SELECT RewardId, COUNT(*) AS n FROM dbo.RewardRedemptions WHERE Status<>'Rejected' GROUP BY RewardId) x
    ON x.RewardId=r.RewardId WHERE r.Stock IS NOT NULL;
  DELETE dbo.RewardRedemptions;
  DELETE dbo.PointTransfers;
  -- מכירות והגרלות: חוזרות לטיוטה, אפשר להפעיל מחדש
  DELETE dbo.AuctionBids;
  UPDATE dbo.Auctions SET Status='Draft', OpenedAt=NULL, EndsAt=NULL, LeaderGuestId=NULL, LeaderBid=NULL,
    WinnerGuestId=NULL, FinalPrice=NULL, ClosedAt=NULL;
  DELETE dbo.RaffleDraws;
  DELETE dbo.RaffleTickets;
  UPDATE dbo.Raffles SET Status='Draft', DrawnAt=NULL, DrawnBy=NULL;
  -- יעד משפחתי
  UPDATE dbo.FamilyGoalMilestones SET ReachedAt=NULL;
  -- יומן הנקודות והארנקים (קודם הביטולים, בגלל ההפניה לתנועה המקורית)
  DELETE dbo.PointTransactions WHERE ReversalOfId IS NOT NULL;
  SET @txns=@@ROWCOUNT;
  DELETE dbo.PointTransactions;
  SET @txns+=@@ROWCOUNT;
  DELETE dbo.PointWallets;
  INSERT dbo.AdminAudit(Action,Details,Actor)
  VALUES('ResetPointsAll',CONCAT(N'Wallets=',@wallets,N' Submissions=',@subs,N' Txns=',@txns),@Admin);
  COMMIT;

  SELECT 'OK' AS Status, @wallets AS Wallets, @subs AS Submissions, @txns AS Transactions;
  SELECT MediaKey FROM @files;
END
GO
