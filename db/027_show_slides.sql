-- עין טובה: מצגת. 1) קריינות לכל שלב (לא רק בפתיחה). 2) שקופיות משלכם: כותרת, טקסט, תמונה, קריינות,
-- או סרטון (למשל קליפ של השיר). בטוח להריץ שוב.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
/* קריינות לשלב מובנה במצגת (welcome, leaderboard, greetings...). הפתיחה נשארת ב־Settings (021). */
IF OBJECT_ID('dbo.ShowNarrations') IS NULL
CREATE TABLE dbo.ShowNarrations(
  SceneKey VARCHAR(20) NOT NULL PRIMARY KEY,
  AudioUrl NVARCHAR(400) NOT NULL,
  Caption NVARCHAR(400) NULL,          -- כתובית על המסך בזמן הקריינות (לא חובה)
  UpdatedAt DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
GO
/* שקופית משלכם. עם VideoUrl: הסרטון מתנגן (אחרי הקריינות, אם יש). בלי: כותרת, טקסט ותמונה */
IF OBJECT_ID('dbo.ShowSlides') IS NULL
CREATE TABLE dbo.ShowSlides(
  SlideId INT IDENTITY PRIMARY KEY,
  SortOrder INT NOT NULL DEFAULT 0,
  Title NVARCHAR(150) NOT NULL,
  Body NVARCHAR(1000) NULL,
  ImageUrl NVARCHAR(400) NULL,         -- /media/images/...
  AudioUrl NVARCHAR(400) NULL,         -- /media/audio/... (קריינות)
  VideoUrl NVARCHAR(400) NULL,         -- /media/video/... או קישור (YouTube / mp4)
  IsActive BIT NOT NULL DEFAULT 1,
  UpdatedAt DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
GO

CREATE OR ALTER PROC dbo.usp_GetShowNarrations AS
BEGIN
  SET NOCOUNT ON;
  SELECT SceneKey, AudioUrl, Caption FROM dbo.ShowNarrations ORDER BY SceneKey;
END
GO
/* @AudioUrl ריק = מחיקת הקריינות של השלב. Status: OK | BadValue (Field) */
CREATE OR ALTER PROC dbo.usp_AdminSaveShowNarration @SceneKey VARCHAR(20), @AudioUrl NVARCHAR(400), @Caption NVARCHAR(400) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  SET @AudioUrl=NULLIF(LTRIM(RTRIM(@AudioUrl)),N''); SET @Caption=NULLIF(LTRIM(RTRIM(@Caption)),N'');
  IF @SceneKey NOT IN ('welcome','leaderboard','greetings','quiz','winner','stats','goal','wall','auction','raffle')
  BEGIN SELECT 'BadValue' AS Status, 'sceneKey' AS Field; RETURN; END
  IF @AudioUrl IS NOT NULL AND @AudioUrl NOT LIKE N'/media/audio/%'
  BEGIN SELECT 'BadValue' AS Status, 'audioUrl' AS Field; RETURN; END

  IF @AudioUrl IS NULL
    DELETE dbo.ShowNarrations WHERE SceneKey=@SceneKey;
  ELSE
  BEGIN
    UPDATE dbo.ShowNarrations SET AudioUrl=@AudioUrl, Caption=@Caption, UpdatedAt=SYSUTCDATETIME() WHERE SceneKey=@SceneKey;
    IF @@ROWCOUNT=0 INSERT dbo.ShowNarrations(SceneKey,AudioUrl,Caption) VALUES(@SceneKey,@AudioUrl,@Caption);
  END
  INSERT dbo.AdminAudit(Action,Details) VALUES('SaveShowNarration',CONCAT(N'Scene=',@SceneKey,N' Audio=',ISNULL(@AudioUrl,N'-')));
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(20)) AS Field;
END
GO

/* @ActiveOnly=1: רק הפעילות (למסך). מנהל: הכול */
CREATE OR ALTER PROC dbo.usp_GetShowSlides @ActiveOnly BIT = 0 AS
BEGIN
  SET NOCOUNT ON;
  SELECT SlideId, SortOrder, Title, Body, ImageUrl, AudioUrl, VideoUrl, IsActive
  FROM dbo.ShowSlides WHERE @ActiveOnly=0 OR IsActive=1
  ORDER BY SortOrder, SlideId;
END
GO
/* @Json: {slideId?, title, body, imageUrl, audioUrl, videoUrl, isActive}. Status: OK | BadValue (Field) | NotFound, ו־Id */
CREATE OR ALTER PROC dbo.usp_AdminSaveShowSlide @Json NVARCHAR(MAX) AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status, CAST(NULL AS VARCHAR(20)) AS Field, CAST(NULL AS INT) AS Id; RETURN; END
  DECLARE @id INT, @title NVARCHAR(200), @body NVARCHAR(1100), @img NVARCHAR(500), @audio NVARCHAR(500), @video NVARCHAR(500), @active BIT;
  SELECT @id=slideId, @title=NULLIF(LTRIM(RTRIM(title)),N''), @body=NULLIF(LTRIM(RTRIM(body)),N''),
         @img=NULLIF(LTRIM(RTRIM(imageUrl)),N''), @audio=NULLIF(LTRIM(RTRIM(audioUrl)),N''),
         @video=NULLIF(LTRIM(RTRIM(videoUrl)),N''), @active=ISNULL(isActive,1)
  FROM OPENJSON(@Json) WITH (slideId INT, title NVARCHAR(200), body NVARCHAR(1100), imageUrl NVARCHAR(500),
                              audioUrl NVARCHAR(500), videoUrl NVARCHAR(500), isActive BIT);
  DECLARE @field VARCHAR(20)=CASE
    WHEN @title IS NULL OR LEN(@title)>150 THEN 'title'
    WHEN LEN(@body)>1000 THEN 'body'
    WHEN @img IS NOT NULL AND (LEN(@img)>400 OR @img NOT LIKE N'/media/images/%') THEN 'imageUrl'
    WHEN @audio IS NOT NULL AND (LEN(@audio)>400 OR @audio NOT LIKE N'/media/audio/%') THEN 'audioUrl'
    WHEN @video IS NOT NULL AND (LEN(@video)>400 OR (@video NOT LIKE N'/media/video/%' AND @video NOT LIKE N'https://%')) THEN 'videoUrl'
  END;
  IF @field IS NOT NULL BEGIN SELECT 'BadValue' AS Status, @field AS Field, @id AS Id; RETURN; END

  IF @id IS NULL
  BEGIN
    INSERT dbo.ShowSlides(SortOrder,Title,Body,ImageUrl,AudioUrl,VideoUrl,IsActive)
    VALUES(ISNULL((SELECT MAX(SortOrder) FROM dbo.ShowSlides),0)+1,@title,@body,@img,@audio,@video,@active);
    SET @id=SCOPE_IDENTITY();
  END
  ELSE
  BEGIN
    UPDATE dbo.ShowSlides SET Title=@title,Body=@body,ImageUrl=@img,AudioUrl=@audio,VideoUrl=@video,IsActive=@active,UpdatedAt=SYSUTCDATETIME()
    WHERE SlideId=@id;
    IF @@ROWCOUNT=0 BEGIN SELECT 'NotFound' AS Status, CAST(NULL AS VARCHAR(20)) AS Field, @id AS Id; RETURN; END
  END
  INSERT dbo.AdminAudit(Action,Details) VALUES('SaveShowSlide',CONCAT(N'SlideId=',@id));
  SELECT 'OK' AS Status, CAST(NULL AS VARCHAR(20)) AS Field, @id AS Id;
END
GO
CREATE OR ALTER PROC dbo.usp_AdminDeleteShowSlide @Id INT AS
BEGIN
  SET NOCOUNT ON;
  DELETE dbo.ShowSlides WHERE SlideId=@Id;
  IF @@ROWCOUNT=0 BEGIN SELECT 'NotFound' AS Status; RETURN; END
  INSERT dbo.AdminAudit(Action,Details) VALUES('DeleteShowSlide',CONCAT(N'SlideId=',@Id));
  SELECT 'OK' AS Status;
END
GO
/* @Json: [3,1,2] (הסדר החדש). מזהים שלא ברשימה נשארים אחרי */
CREATE OR ALTER PROC dbo.usp_AdminReorderShowSlides @Json NVARCHAR(MAX) AS
BEGIN
  SET NOCOUNT ON;
  IF ISJSON(@Json)<>1 BEGIN SELECT 'BadValue' AS Status; RETURN; END
  UPDATE s SET SortOrder=CAST(j.[key] AS INT)+1
  FROM dbo.ShowSlides s JOIN OPENJSON(@Json) j ON s.SlideId=TRY_CAST(j.[value] AS INT);
  UPDATE dbo.ShowSlides SET SortOrder=100000+SlideId
  WHERE SlideId NOT IN (SELECT TRY_CAST([value] AS INT) FROM OPENJSON(@Json) WHERE TRY_CAST([value] AS INT) IS NOT NULL);
  SELECT 'OK' AS Status;
END
GO
