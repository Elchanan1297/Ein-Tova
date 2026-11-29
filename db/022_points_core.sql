-- עין טובה: נקודות ומשימות (שלב א׳), סכמה. ראה docs/points-plan.md. בטוח להריץ שוב.
-- תוספתי בלבד: טבלאות חדשות, ושתי עמודות עם ברירת מחדל (Guests.IsTest, AdminAudit.Actor).
-- הכול כבוי כברירת מחדל (PointsEnabled=0, MissionsEnabled=0): אין שום שינוי בהתנהגות הקיימת עד שמדליקים.
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
IF COL_LENGTH('dbo.Guests','IsTest') IS NULL
  ALTER TABLE dbo.Guests ADD IsTest BIT NOT NULL CONSTRAINT DF_Guests_IsTest DEFAULT 0;
IF COL_LENGTH('dbo.AdminAudit','Actor') IS NULL
  ALTER TABLE dbo.AdminAudit ADD Actor NVARCHAR(50) NULL;
GO

/* ===== ארנק: היתרה היא מטמון. מקור האמת: PointTransactions ===== */
IF OBJECT_ID('dbo.PointWallets') IS NULL
CREATE TABLE dbo.PointWallets(
  GuestId INT NOT NULL PRIMARY KEY REFERENCES dbo.Guests(GuestId),
  Balance INT NOT NULL DEFAULT 0,
  Reserved INT NOT NULL DEFAULT 0,        -- נקודות שמורות (מימוש ממתין, הצעה במכירה). שלב ב׳/ג׳
  TotalEarned INT NOT NULL DEFAULT 0,     -- נצבר מפעילות (CountsTowardGoal=1)
  UpdatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  RowVersion ROWVERSION,
  CONSTRAINT CK_PointWallets_Balance CHECK (Balance >= 0),
  CONSTRAINT CK_PointWallets_Reserved CHECK (Reserved >= 0 AND Reserved <= Balance));
GO
IF OBJECT_ID('dbo.PointTransactions') IS NULL
CREATE TABLE dbo.PointTransactions(
  TxnId INT IDENTITY PRIMARY KEY,
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  Type VARCHAR(30) NOT NULL,              -- MissionReward | GameReward | AdminBonus | AdminAdjustment | Reversal | GiftSent | GiftReceived | RewardPurchase | Refund ...
  Amount INT NOT NULL,
  BalanceAfter INT NOT NULL,
  SourceType VARCHAR(30) NULL,            -- Submission | AutoMission | Admin | Txn
  SourceId INT NULL,
  IdempotencyKey VARCHAR(100) NOT NULL,
  CountsTowardGoal BIT NOT NULL DEFAULT 0,
  Description NVARCHAR(300) NULL,
  AdminName NVARCHAR(50) NULL,
  ReversalOfId INT NULL REFERENCES dbo.PointTransactions(TxnId),
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_PointTransactions_Amount CHECK (Amount <> 0));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_PointTransactions_Key')
  CREATE UNIQUE INDEX UX_PointTransactions_Key ON dbo.PointTransactions(IdempotencyKey);
-- אין זיכוי כפול על אותו מקור (הגשה / משימה אוטומטית) לאותו מוזמן
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_PointTransactions_Source')
  CREATE UNIQUE INDEX UX_PointTransactions_Source ON dbo.PointTransactions(GuestId, SourceType, SourceId, Type)
  WHERE SourceType IN ('Submission','AutoMission');
-- כל תנועה מבוטלת פעם אחת לכל היותר
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_PointTransactions_Reversal')
  CREATE UNIQUE INDEX UX_PointTransactions_Reversal ON dbo.PointTransactions(ReversalOfId) WHERE ReversalOfId IS NOT NULL;
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_PointTransactions_Guest')
  CREATE INDEX IX_PointTransactions_Guest ON dbo.PointTransactions(GuestId, TxnId DESC);
GO

/* ===== משימות ===== */
IF OBJECT_ID('dbo.Missions') IS NULL
CREATE TABLE dbo.Missions(
  MissionId INT IDENTITY PRIMARY KEY,
  Title NVARCHAR(120) NOT NULL,
  Description NVARCHAR(1000) NULL,
  Icon VARCHAR(30) NULL,                  -- שם אייקון באפליקציה
  ImageUrl NVARCHAR(300) NULL,            -- /media/images/... (העלאת מנהל)
  Points INT NOT NULL,
  Kind VARCHAR(10) NOT NULL DEFAULT 'Manual',        -- Manual | Auto | Flash (שלב ב׳)
  InputType VARCHAR(20) NOT NULL DEFAULT 'ShortText',-- ShortText | LongText | Image | Audio | SongLink | Choice | SimpleConfirm | AutoDetected
  RequiresApproval BIT NOT NULL DEFAULT 1,
  AutoEvent VARCHAR(30) NULL,             -- GameStarted | GameFinished (Kind=Auto)
  OpensAt DATETIME2 NULL,
  ClosesAt DATETIME2 NULL,
  MaxPerParticipant INT NOT NULL DEFAULT 1,
  MaxTotal INT NULL,
  Multiplier DECIMAL(4,2) NOT NULL DEFAULT 1,
  SortOrder INT NOT NULL DEFAULT 0,
  IsActive BIT NOT NULL DEFAULT 0,
  IsSecret BIT NOT NULL DEFAULT 0,        -- לא מופיעה לפני שנפתחה
  ConfigJson NVARCHAR(MAX) NULL,          -- {"choices":["..."],"maxLength":500}
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  UpdatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  CONSTRAINT CK_Missions_Points CHECK (Points >= 0 AND Points <= 100000),
  CONSTRAINT CK_Missions_Kind CHECK (Kind IN ('Manual','Auto','Flash')),
  CONSTRAINT CK_Missions_Max CHECK (MaxPerParticipant >= 1 AND (MaxTotal IS NULL OR MaxTotal >= 1)),
  CONSTRAINT CK_Missions_Multiplier CHECK (Multiplier > 0 AND Multiplier <= 10));
GO
-- קהל יעד: בלי שורות = כולם. שורה עם GuestId או עם FamilyId
IF OBJECT_ID('dbo.MissionAssignments') IS NULL
CREATE TABLE dbo.MissionAssignments(
  AssignmentId INT IDENTITY PRIMARY KEY,
  MissionId INT NOT NULL REFERENCES dbo.Missions(MissionId) ON DELETE CASCADE,
  GuestId INT NULL REFERENCES dbo.Guests(GuestId),
  FamilyId INT NULL REFERENCES dbo.Families(FamilyId),
  CONSTRAINT CK_MissionAssignments_One CHECK ((GuestId IS NULL AND FamilyId IS NOT NULL) OR (GuestId IS NOT NULL AND FamilyId IS NULL)));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_MissionAssignments')
  CREATE UNIQUE INDEX UX_MissionAssignments ON dbo.MissionAssignments(MissionId, GuestId, FamilyId);
GO

/* ===== הגשות ===== */
IF OBJECT_ID('dbo.MissionSubmissions') IS NULL
CREATE TABLE dbo.MissionSubmissions(
  SubmissionId INT IDENTITY PRIMARY KEY,
  MissionId INT NOT NULL REFERENCES dbo.Missions(MissionId),
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  Attempt INT NOT NULL DEFAULT 1,
  Status VARCHAR(20) NOT NULL DEFAULT 'PendingApproval',  -- PendingApproval | Approved | RequiresRevision | Rejected | Cancelled
  PayloadText NVARCHAR(2000) NULL,        -- טקסט, קישור או הבחירה
  MediaKind VARCHAR(10) NULL,             -- image | audio
  MediaKey VARCHAR(64) NULL,              -- שם תיקייה באחסון הפרטי (Submissions__Root)
  MediaType VARCHAR(40) NULL,             -- image/webp, audio/mp4 ...
  ReviewerNote NVARCHAR(500) NULL,
  PointsAwarded INT NULL,
  BonusPoints INT NOT NULL DEFAULT 0,
  Visibility VARCHAR(10) NOT NULL DEFAULT 'Private',      -- Private | Family | Screen | Album
  PublishAt DATETIME2 NULL,
  PublishedAt DATETIME2 NULL,
  LockedBy NVARCHAR(50) NULL,
  LockedUntil DATETIME2 NULL,
  ReviewedBy NVARCHAR(50) NULL,
  ReviewedAt DATETIME2 NULL,
  IdempotencyKey VARCHAR(100) NOT NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  UpdatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  RowVersion ROWVERSION,
  CONSTRAINT CK_MissionSubmissions_Status CHECK (Status IN ('PendingApproval','Approved','RequiresRevision','Rejected','Cancelled')),
  CONSTRAINT CK_MissionSubmissions_Visibility CHECK (Visibility IN ('Private','Family','Screen','Album')));
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='UX_MissionSubmissions_Key')
  CREATE UNIQUE INDEX UX_MissionSubmissions_Key ON dbo.MissionSubmissions(GuestId, IdempotencyKey);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_MissionSubmissions_Status')
  CREATE INDEX IX_MissionSubmissions_Status ON dbo.MissionSubmissions(Status, CreatedAt);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_MissionSubmissions_Guest')
  CREATE INDEX IX_MissionSubmissions_Guest ON dbo.MissionSubmissions(GuestId, MissionId);
GO
-- היסטוריית החלטות והגשות חוזרות (Snapshot = התוכן הקודם, כשמגישים שוב אחרי תיקון)
IF OBJECT_ID('dbo.MissionSubmissionReviews') IS NULL
CREATE TABLE dbo.MissionSubmissionReviews(
  ReviewId INT IDENTITY PRIMARY KEY,
  SubmissionId INT NOT NULL REFERENCES dbo.MissionSubmissions(SubmissionId),
  Attempt INT NOT NULL,
  Decision VARCHAR(20) NOT NULL,          -- Approve | Revise | Reject | Resubmit | Cancel | AutoApprove
  Note NVARCHAR(500) NULL,
  AdminName NVARCHAR(50) NULL,
  Snapshot NVARCHAR(2000) NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME());
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_MissionSubmissionReviews_Sub')
  CREATE INDEX IX_MissionSubmissionReviews_Sub ON dbo.MissionSubmissionReviews(SubmissionId, ReviewId);
GO
IF OBJECT_ID('dbo.ContentPublications') IS NULL
CREATE TABLE dbo.ContentPublications(
  PublicationId INT IDENTITY PRIMARY KEY,
  SubmissionId INT NOT NULL REFERENCES dbo.MissionSubmissions(SubmissionId),
  Target VARCHAR(10) NOT NULL,            -- Family | Screen | Album
  PublishedBy NVARCHAR(50) NULL,
  PublishedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(),
  UnpublishedAt DATETIME2 NULL,
  CONSTRAINT CK_ContentPublications_Target CHECK (Target IN ('Family','Screen','Album')));
GO

/* ===== התראות ===== */
IF OBJECT_ID('dbo.Notifications') IS NULL
CREATE TABLE dbo.Notifications(
  NotificationId INT IDENTITY PRIMARY KEY,
  GuestId INT NOT NULL REFERENCES dbo.Guests(GuestId),
  Type VARCHAR(30) NOT NULL,              -- PointsReceived | SubmissionApproved | SubmissionRevision | SubmissionRejected | MissionNew | Broadcast
  Title NVARCHAR(120) NOT NULL,
  Body NVARCHAR(500) NULL,
  Link NVARCHAR(200) NULL,
  ReadAt DATETIME2 NULL,
  CreatedAt DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME());
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE name='IX_Notifications_Guest')
  CREATE INDEX IX_Notifications_Guest ON dbo.Notifications(GuestId, NotificationId DESC) INCLUDE(ReadAt);
GO

/* ===== הגדרות (כולן כבויות) ===== */
MERGE dbo.Settings AS t USING (VALUES
  ('PointsEnabled',N'0',N'1 = ארנק נקודות פעיל'),
  ('MissionsEnabled',N'0',N'1 = לוח משימות פעיל (דורש גם PointsEnabled)'),
  ('RewardsEnabled',N'0',N'שלב ב׳: חנות תגמולים'),
  ('GiftsEnabled',N'0',N'שלב ב׳: העברת נקודות במתנה'),
  ('GoalEnabled',N'0',N'שלב ב׳: יעד משפחתי'),
  ('FlashEnabled',N'0',N'שלב ב׳: משימות בזק'),
  ('PointsLeaderboardEnabled',N'0',N'דירוג אישי של נקודות (כבוי: פרגון ולא תחרות)'),
  ('PointsCurrencyName',N'נקודות טובות',N'שם המטבע באפליקציה'),
  ('AdminLockMinutes',N'5',N'כמה דקות פריט במרכז האישורים נעול למנהל שפתח אותו'),
  ('MissionMaxTextLength',N'1000',N'אורך מקסימלי לטקסט בהגשה'),
  ('PointsPausedWindows',NULL,N'JSON: [{"from":"2026-12-04T14:00:00Z","to":"2026-12-05T17:00:00Z"}] בזמנים האלה אי אפשר להגיש')
) AS s(k,v,n) ON t.SettingKey=s.k
WHEN NOT MATCHED THEN INSERT(SettingKey,SettingValue,Note) VALUES(s.k,s.v,s.n);
GO
