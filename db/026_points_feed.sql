-- עין טובה: הפיד המשפחתי. מציג למוזמנים הגשות שאושרו ופורסמו ל־Family (פרסום פעיל, PublishAt שהגיע).
-- הבדיקה כאן, בשרת: תוכן פרטי או שלא אושר לא יוצא אף פעם. בלי שינוי סכמה. בטוח להריץ שוב. להריץ אחרי 025.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
/* הפריטים (חדשים קודם), ובכל שורה Total = כמה יש בסך הכול (לדפדוף) */
CREATE OR ALTER PROC dbo.usp_GetFamilyFeed @Skip INT=0, @Take INT=20 AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @now DATETIME2=SYSUTCDATETIME();
  DECLARE @items TABLE(SubmissionId INT PRIMARY KEY, PublishedAt DATETIME2);
  INSERT @items
    SELECT s.SubmissionId, s.PublishedAt FROM dbo.MissionSubmissions s
    WHERE s.Status='Approved' AND s.Visibility='Family' AND s.PublishedAt<=@now
      AND EXISTS(SELECT 1 FROM dbo.ContentPublications p WHERE p.SubmissionId=s.SubmissionId AND p.Target='Family' AND p.UnpublishedAt IS NULL);

  SELECT s.SubmissionId, g.FullName AS GuestName, f.Name AS FamilyName, m.Title AS MissionTitle, m.InputType,
    s.PayloadText, s.MediaKind, s.PublishedAt, COUNT(*) OVER() AS Total
  FROM @items i
  JOIN dbo.MissionSubmissions s ON s.SubmissionId=i.SubmissionId
  JOIN dbo.Missions m ON m.MissionId=s.MissionId
  JOIN dbo.Guests g ON g.GuestId=s.GuestId JOIN dbo.Families f ON f.FamilyId=g.FamilyId
  ORDER BY i.PublishedAt DESC, i.SubmissionId DESC
  OFFSET (CASE WHEN @Skip>0 THEN @Skip ELSE 0 END) ROWS FETCH NEXT (CASE WHEN @Take BETWEEN 1 AND 50 THEN @Take ELSE 20 END) ROWS ONLY;
END
GO
