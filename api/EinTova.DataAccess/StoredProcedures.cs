namespace EinTova.DataAccess;

/// <summary>כל שמות הפרוצדורות במקום אחד</summary>
internal static class StoredProcedures
{
    // ציבורי וכניסה
    public const string GetPublicConfig = "usp_GetPublicConfig";
    public const string LoginByCode = "usp_LoginByCode";
    public const string LoginByPhone = "usp_LoginByPhone";

    // משחק
    public const string StartAttempt = "usp_StartAttempt";
    public const string NextQuestion = "usp_NextQuestion";
    public const string SubmitAnswer = "usp_SubmitAnswer";
    public const string TimeoutQuestion = "usp_TimeoutQuestion";
    public const string PhoneJoinAttempt = "usp_PhoneJoinAttempt";
    public const string GetDashboard = "usp_GetDashboard";
    public const string GetDashboardCharts = "usp_GetDashboardCharts";
    public const string AiGetStatus = "usp_AiGetStatus";
    public const string AiGetCached = "usp_AiGetCached";
    public const string AiSave = "usp_AiSave";
    public const string AiSetPublished = "usp_AiSetPublished";
    public const string AdminSetResultsPublished = "usp_AdminSetResultsPublished";
    public const string GetVoiceClip = "usp_GetVoiceClip";
    public const string GetLeaderboard = "usp_GetLeaderboard";

    // תוכן
    public const string GetProgram = "usp_GetProgram";
    public const string GetGreetings = "usp_GetGreetings";
    public const string AdminListGreetings = "usp_AdminListGreetings";
    public const string AdminSaveGreeting = "usp_AdminSaveGreeting";
    public const string AdminDeleteGreeting = "usp_AdminDeleteGreeting";
    public const string AdminReorderGreetings = "usp_AdminReorderGreetings";
    public const string AdminListProgram = "usp_AdminListProgram";
    public const string AdminSaveProgramItem = "usp_AdminSaveProgramItem";
    public const string AdminDeleteProgramItem = "usp_AdminDeleteProgramItem";
    public const string AdminListVoiceClips = "usp_AdminListVoiceClips";
    public const string AdminSaveVoiceClip = "usp_AdminSaveVoiceClip";
    public const string AdminDeleteVoiceClip = "usp_AdminDeleteVoiceClip";

    // ניהול: הגדרות וסטטיסטיקה
    public const string AdminGetSettings = "usp_AdminGetSettings";
    public const string AdminSaveSettings = "usp_AdminSaveSettings";
    public const string AdminGameStats = "usp_AdminGameStats";
    public const string AdminResetAllAttempts = "usp_AdminResetAllAttempts";

    // ניהול: שאלות
    public const string AdminListQuestions = "usp_AdminListQuestions";
    public const string AdminSaveQuestion = "usp_AdminSaveQuestion";
    public const string AdminDeleteQuestion = "usp_AdminDeleteQuestion";
    public const string AdminReorderQuestions = "usp_AdminReorderQuestions";
    public const string AdminImportQuestions = "usp_AdminImportQuestions";

    // ניהול: מוזמנים ומשפחות
    public const string AdminListGuests = "usp_AdminListGuests";
    public const string AdminSaveFamily = "usp_AdminSaveFamily";
    public const string AdminDeleteFamily = "usp_AdminDeleteFamily";
    public const string AdminSaveGuest = "usp_AdminSaveGuest";
    public const string AdminDeleteGuest = "usp_AdminDeleteGuest";
    public const string AdminNewGuestCode = "usp_AdminNewGuestCode";
    public const string AdminResetAttempt = "usp_AdminResetAttempt";
    public const string AdminImportGuests = "usp_AdminImportGuests";

    // מסע בזמן
    public const string GetPhotoLimits = "usp_GetPhotoLimits";
    public const string FindPhotoDuplicate = "usp_FindPhotoDuplicate";
    public const string AddPhoto = "usp_AddPhoto";
    public const string AdminListPhotos = "usp_AdminListPhotos";
    public const string AdminUpdatePhotoMeta = "usp_AdminUpdatePhotoMeta";
    public const string AdminReorderPhotos = "usp_AdminReorderPhotos";
    public const string DeletePhoto = "usp_DeletePhoto";
    public const string GetPhotoFile = "usp_GetPhotoFile";
    public const string ListPublishedPhotos = "usp_ListPublishedPhotos";
    public const string TogglePhotoLike = "usp_TogglePhotoLike";
    public const string GetSlideshow = "usp_GetSlideshow";

    // Save the date
    public const string GetSaveTheDate = "usp_GetSaveTheDate";
    public const string AdminSaveSaveTheDate = "usp_AdminSaveSaveTheDate";

    // חידון במצגת
    public const string GetShowQuiz = "usp_GetShowQuiz";
    public const string GetShowQuizStats = "usp_GetShowQuizStats";
    public const string GetShowOpening = "usp_GetShowOpening";
    public const string AdminSaveShowOpening = "usp_AdminSaveShowOpening";
    public const string GetShowNarrations = "usp_GetShowNarrations";
    public const string AdminSaveShowNarration = "usp_AdminSaveShowNarration";
    public const string GetShowSlides = "usp_GetShowSlides";
    public const string AdminSaveShowSlide = "usp_AdminSaveShowSlide";
    public const string AdminDeleteShowSlide = "usp_AdminDeleteShowSlide";
    public const string AdminReorderShowSlides = "usp_AdminReorderShowSlides";

    // נקודות ומשימות (022, 023)
    public const string GetPointsConfig = "usp_GetPointsConfig";
    public const string GetMissions = "usp_GetMissions";
    public const string GetMission = "usp_GetMission";
    public const string SubmitMission = "usp_SubmitMission";
    public const string ResubmitMission = "usp_ResubmitMission";
    public const string CancelSubmission = "usp_CancelSubmission";
    public const string GetMyWallet = "usp_GetMyWallet";
    public const string GetMyTransactions = "usp_GetMyTransactions";
    public const string GetMySubmissions = "usp_GetMySubmissions";
    public const string GetSubmissionMedia = "usp_GetSubmissionMedia";
    public const string GetNotifications = "usp_GetNotifications";
    public const string MarkNotificationsRead = "usp_MarkNotificationsRead";
    public const string PointsGrantAuto = "usp_PointsGrantAuto";
    public const string PointsSyncAuto = "usp_PointsSyncAuto";
    public const string PointsAnnounceMissions = "usp_PointsAnnounceMissions";
    public const string AdminListMissions = "usp_AdminListMissions";
    public const string AdminSaveMission = "usp_AdminSaveMission";
    public const string AdminDuplicateMission = "usp_AdminDuplicateMission";
    public const string AdminSetMissionActive = "usp_AdminSetMissionActive";
    public const string AdminDeleteMission = "usp_AdminDeleteMission";
    public const string AdminSubmissionQueue = "usp_AdminSubmissionQueue";
    public const string AdminSubmissionHistory = "usp_AdminSubmissionHistory";
    public const string AdminSubmissionLock = "usp_AdminSubmissionLock";
    public const string AdminSubmissionDecide = "usp_AdminSubmissionDecide";
    public const string AdminSubmissionsApproveBulk = "usp_AdminSubmissionsApproveBulk";
    public const string AdminSubmissionPublish = "usp_AdminSubmissionPublish";
    public const string AdminPointsGrant = "usp_AdminPointsGrant";
    public const string AdminPointsReverse = "usp_AdminPointsReverse";
    public const string AdminWallets = "usp_AdminWallets";
    public const string AdminGuestTransactions = "usp_AdminGuestTransactions";
    public const string AdminSetTestGuest = "usp_AdminSetTestGuest";
    public const string AdminResetTestData = "usp_AdminResetTestData";
    public const string AdminDeleteSubmission = "usp_AdminDeleteSubmission";
    public const string AdminResetPointsAll = "usp_AdminResetPointsAll";
    public const string AdminPointsDashboard = "usp_AdminPointsDashboard";
    public const string AdminBroadcast = "usp_AdminBroadcast";
    public const string AdminGetPointsSettings = "usp_AdminGetPointsSettings";
    public const string AdminSavePointsSettings = "usp_AdminSavePointsSettings";

    // נקודות, שלב ב׳ (024)
    public const string GetRewards = "usp_GetRewards";
    public const string GetMyRedemptions = "usp_GetMyRedemptions";
    public const string RedeemReward = "usp_RedeemReward";
    public const string GiftRecipients = "usp_GiftRecipients";
    public const string SendGift = "usp_SendGift";
    public const string GetMyGifts = "usp_GetMyGifts";
    public const string GetGoal = "usp_GetGoal";
    public const string GoalCheckMilestones = "usp_GoalCheckMilestones";
    public const string GetActiveFlash = "usp_GetActiveFlash";
    public const string GetScreenWall = "usp_GetScreenWall";
    public const string AdminListRewards = "usp_AdminListRewards";
    public const string AdminSaveReward = "usp_AdminSaveReward";
    public const string AdminDeleteReward = "usp_AdminDeleteReward";
    public const string AdminListRedemptions = "usp_AdminListRedemptions";
    public const string AdminRedemptionDecide = "usp_AdminRedemptionDecide";
    public const string AdminGiftMessages = "usp_AdminGiftMessages";
    public const string AdminGiftMessageDecide = "usp_AdminGiftMessageDecide";
    public const string AdminGetGoal = "usp_AdminGetGoal";
    public const string AdminSaveGoal = "usp_AdminSaveGoal";
    public const string AdminLaunchFlash = "usp_AdminLaunchFlash";

    // נקודות, שלב ג׳ (025)
    public const string GetCurrentAuction = "usp_GetCurrentAuction";
    public const string PlaceBid = "usp_PlaceBid";
    public const string CloseAuction = "usp_CloseAuction";
    public const string AuctionsDue = "usp_AuctionsDue";
    public const string AdminListAuctions = "usp_AdminListAuctions";
    public const string AdminSaveAuction = "usp_AdminSaveAuction";
    public const string AdminOpenAuction = "usp_AdminOpenAuction";
    public const string AdminCancelAuction = "usp_AdminCancelAuction";
    public const string GetRaffles = "usp_GetRaffles";
    public const string BuyRaffleTickets = "usp_BuyRaffleTickets";
    public const string AdminListRaffles = "usp_AdminListRaffles";
    public const string AdminSaveRaffle = "usp_AdminSaveRaffle";
    public const string AdminOpenRaffle = "usp_AdminOpenRaffle";
    public const string GetRaffleEntries = "usp_GetRaffleEntries";
    public const string RecordRaffleDraw = "usp_RecordRaffleDraw";
    public const string AdminCancelRaffle = "usp_AdminCancelRaffle";
    public const string AdminAlbumItems = "usp_AdminAlbumItems";
    public const string GetShowRaffle = "usp_GetShowRaffle";

    // הפיד המשפחתי (026)
    public const string GetFamilyFeed = "usp_GetFamilyFeed";

    // הגמר המוזיקלי (029)
    public const string GetMusicLive = "usp_GetMusicLive";
    public const string MusicGetQuestions = "usp_MusicGetQuestions";
    public const string MusicIntro = "usp_MusicIntro";
    public const string MusicAsk = "usp_MusicAsk";
    public const string MusicHold = "usp_MusicHold";
    public const string MusicReveal = "usp_MusicReveal";
    public const string MusicEnd = "usp_MusicEnd";
    public const string MusicVoid = "usp_MusicVoid";
    public const string MusicSubmit = "usp_MusicSubmit";
    public const string GetMusicStats = "usp_GetMusicStats";
    public const string GetMusicSettings = "usp_GetMusicSettings";
    public const string AdminSaveMusicSettings = "usp_AdminSaveMusicSettings";
}
