-- עין טובה: פתיחת האירוע במצגת (סצנת opening). קריינות (קובץ קול שהועלה) + כותרת + שורות טקסט.
-- בלי שינוי סכמה: רק שורות חדשות ב־Settings. בטוח להריץ שוב.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
MERGE dbo.Settings AS t USING (VALUES
 ('ShowOpeningAudioUrl',NULL,N'פתיחת האירוע: קובץ הקריינות (/media/audio/...)'),
 ('ShowOpeningTitle',N'ברוכים הבאים',N'פתיחת האירוע: הכותרת שנשארת בסוף'),
 ('ShowOpeningLines',NULL,N'פתיחת האירוע: שורות שמופיעות לאורך הקריינות, שורה בכל שורה')
) AS s(k,v,n) ON t.SettingKey=s.k WHEN NOT MATCHED THEN INSERT(SettingKey,SettingValue,Note) VALUES(s.k,s.v,s.n);
GO
CREATE OR ALTER PROC dbo.usp_GetShowOpening AS
BEGIN
  SET NOCOUNT ON;
  SELECT dbo.fn_Setting('ShowOpeningAudioUrl') AS AudioUrl,
    ISNULL(dbo.fn_Setting('ShowOpeningTitle'),N'ברוכים הבאים') AS Title,
    dbo.fn_Setting('ShowOpeningLines') AS Lines;
END
GO
/* @Json: {"AudioUrl":"/media/audio/x.mp3","Title":"...","Lines":"שורה\nשורה"}. רק המפתחות שנשלחו מתעדכנים.
   Settings.SettingValue הוא NVARCHAR(400), לכן השורות עד 400 תווים.
   מחזיר Status: OK | BadKey | BadValue, ו־Field */
CREATE OR ALTER PROC dbo.usp_AdminSaveShowOpening @Json NVARCHAR(MAX) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, CAST(NULL AS VARCHAR(50)) AS Field; RETURN; END
  DECLARE @s TABLE(k VARCHAR(50) PRIMARY KEY, v NVARCHAR(MAX) NULL);
  INSERT @s SELECT [key], NULLIF(LTRIM(RTRIM([value])),N'') FROM OPENJSON(@Json);

  DECLARE @bad VARCHAR(50)=(SELECT TOP 1 k FROM @s WHERE k NOT IN ('AudioUrl','Title','Lines'));
  IF @bad IS NOT NULL BEGIN SELECT 'BadKey' AS Status, @bad AS Field; RETURN; END
  SELECT TOP 1 @bad=k FROM @s WHERE LEN(v)>400
    OR (k='AudioUrl' AND v IS NOT NULL AND v NOT LIKE N'/media/audio/%');
  IF @bad IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @bad AS Field; RETURN; END

  UPDATE t SET SettingValue=s.v FROM dbo.Settings t JOIN @s s ON t.SettingKey='ShowOpening'+s.k;
  INSERT dbo.AdminAudit(Action,Details) VALUES('SaveShowOpening',LEFT(@Json,400));
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(50)) AS Field;
END
GO
