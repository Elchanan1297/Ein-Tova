# נקודות, משימות ותגמולים: ניתוח ותוכנית

> **מצב (2026-12-01): שלבים א׳, ב׳ ו־ג׳ מומשו, והשלמות (030): התראה על משימה חדשה, משימה אוטומטית "ענה נכון", תמונה למשימה ולתגמול, פרסום מתוזמן, סינון לפי משתתף, ניקוי טקסט בשרת.** לא נבנו: שיתוף פעולה בבזק, המרת HEIC בשרת, בדיקת אורך הקלטה בשרת, אלבום PDF, דירוג אישי ופילוח יעד.
> **מצב קודם (2026-11-30):** אלבום הברכות הוא ZIP עם דף HTML מוכן להדפסה (בלי PDF).
> **מצב שלב ב׳:** בשלב ב׳ לא נכלל פיד משפחתי (תוכן `Family`) ו"שיתוף פעולה" במשימת בזק (מספר משתתפים נדרש).
> **שלב א׳:** (ההחלטות בסעיף 9 אושרו כמו שהומלצו). שינוי אחד מהתוכנית: ההגדרות של הנקודות בדף `/admin/points` ("הדלקה והגדרות") ולא בטאב שישי בדף ההגדרות הכללי, כדי לא לגעת בטופס הקיים.
> המסמך נכתב כשלב ניתוח (סעיף 13 באפיון).
> תאריך האירוע: 14.1.2027 (חמישי בערב). היום 29.11.2026, כלומר כשישה וחצי שבועות.

---

## 1. תמונת מצב של הארכיטקטורה

| נושא | מה קיים | השלכה על ההרחבה |
|---|---|---|
| שכבות | `Models` → `DataAccess` (Repositories `internal`, רק פרוצדורות) → `Infrastructure` → `Business` (ממשק + מימוש `internal`) → `Api` (Mapping דק). | כל מודול חדש באותה תבנית: Repository → Service → `Mapping/`. כל לוגיקת נקודות בפרוצדורות. |
| משתתפים | `Guests` (GuestId, FamilyId, IsActive). אין טבלת משתמשים אחרת. 6 משפחות ב־`Families`. | "Participant" = `GuestId`. לא יוצרים מערכת משתמשים. |
| הזדהות | JWT: מוזמן = claim `gid` (7 ימים), מנהל = `role=admin` (12 שעות). מדיניות `guest` / `admin`. | **אין זהות למנהל**: סיסמה אחת לכולם. נעילת פריט ו־Audit צריכים שם מנהל (ראו 3). |
| SignalR | `ShowHub` (מנהל, מצגת), `StateHub` (אנונימי, נעילה), `DashboardHub` (מנהל, `changed` בלי מטען). הטוקן ב־query רק ל־`/hubs`. | Hub חדש לנקודות עם קבוצה לכל מוזמן ולמנהלים. דפוס "changed + משיכה מחדש" כבר מוכח בדשבורד. |
| Settings | `Settings(SettingKey VARCHAR(50), SettingValue NVARCHAR(400))`, `fn_Setting`. שמירה ב־`usp_AdminSaveSettings` עם רשימת מפתחות סגורה. `usp_GetPublicConfig` מחזיר עמודות קבועות, ו־`/api/config` ממזג אליו את Save the date (no-store, לא ב־SW). | הדגלים והגדרות הנקודות: פרוצדורות נפרדות (`usp_GetPointsConfig`, `usp_AdminSavePointsSettings`), וממוזגים ל־`/api/config` כמו Save the date. לא נוגעים בפרוצדורות הקיימות. |
| Audit | `AdminAudit(At, Action, Details NVARCHAR(400))`, נכתב בתוך הפרוצדורות. | ממשיכים להשתמש. תוספת: עמודה `Actor` (שם מנהל). |
| העלאת קבצים | מנהל: `MediaService` (WebP, ציבורי ב־`/media`). תמונות "מסע בזמן": `PhotoProcessor` (magic bytes, סיבוב, בלי EXIF/GPS, WebP), אחסון פרטי ב־`Photos__Root`, כתובות חתומות HMAC (`PhotoUrls`). | הגשות של מוזמנים **לא** ב־`/media` הציבורי. ממחזרים את `PhotoProcessor` ואת החתימה, ואחסון פרטי חדש (`Submissions__Root`). |
| נעילה ודגלים | `SaveTheDateMiddleware` מחזיר 423 לכל `/api` בזמן נעילה. כתובת API לא קיימת = 404. | דגל כבוי = 404 (כמו כתובת שלא קיימת). נעילת Save the date תחול אוטומטית על הנקודות. |
| מצגת | `ShowState` בזיכרון + סצנות (`opening`, `quiz`, `stats` ...) + `IShowNotifier`. | סצנות חדשות (`goal`, `wall`) באותה תשתית. בדיקת "מאושר ופורסם" בפרוצדורה. |
| דשבורד | `DashboardSignal.Touch()` → `DashboardPulse` (1.5 שניות). | אותו דפוס לתור האישורים ולמד היעד (לא שולחים על כל תנועה). |
| מגבלות קצב | `AddRateLimiter` עם Login / AdminLogin. | מדיניות חדשה לפי `gid` להגשות, מתנות ורכישות. |
| Web | Angular 22 zoneless, OnPush, Signals, `httpResource`, פיצ'רים עצלים. `ConfigStore` טוען `/api/config` בכל חזרה לאפליקציה. אין Reactive Forms בפרויקט (טפסים ב־Signals). | ממשיכים עם Signals כמו בשאר הניהול (לא מכניסים Reactive Forms רק בשביל זה, אלא אם תרצה). |
| סרגל טאבים | כבר 6 טאבים. | אין מקום לשביעי בטלפון. ראו 5. |
| בדיקות | אין פרויקט בדיקות. | נוסיף סקריפט בדיקת קבלה ב־SQL וסקריפט עומס קטן (ראו 7). |
| אירוח | App Service אחד, SignalR וזיכרון בתוך התהליך. | בסדר לעשרות עד מאות. אסור להגדיל ל־2 מופעים בלי Azure SignalR (גם היום). |

## 2. מה ממחזרים
- `Guests` / `Families` / JWT / מדיניות guest+admin, כולל `TokenService.GuestId`.
- `Settings` + `fn_Setting`, מיזוג ל־`/api/config` (כמו `SaveTheDate`).
- `AdminAudit` (עם עמודת `Actor`).
- `PhotoProcessor` + `ImageTools` (עיבוד תמונה), `PhotoUrls` (כתובת חתומה), `PathGuard` ואחסון בדיסק.
- `DashboardSignal`/`Pulse` כדפוס לדחיפות מרוכזות.
- `ShowState` / `IShowNotifier` / שלט `/admin/show` לסצנות חדשות.
- `ErrorHandlingMiddleware`, `MappingResults.FromStatus` (Status מהפרוצדורה → 200/400).
- Web: `eye-loader`, `icon`, `app-select`, `glass.css`, `admin.scss`, מעטפת הניהול, `ConfigStore`, `AuthStore` ו־interceptor, רכיב תצוגת הדשבורד.

## 3. שינויים בבסיס הנתונים (תוספתיים בלבד)

### `022_points_core.sql` (שלב א׳)
תוספות לטבלאות קיימות (עמודה עם ברירת מחדל, לא משנה שום פרוצדורה קיימת; בדקתי שאין `SELECT *` או `INSERT` בלי רשימת עמודות על הטבלאות האלה):
- `Guests.IsTest BIT NOT NULL DEFAULT 0`
- `AdminAudit.Actor NVARCHAR(50) NULL`

טבלאות חדשות (שמות לפי האפיון, `GuestId` במקום `ParticipantId`):
- `PointWallets(GuestId PK/FK, Balance, Reserved, TotalEarned, RowVersion)`, `CHECK(Balance>=0)`, `CHECK(Reserved>=0)`, `CHECK(Reserved<=Balance)`.
- `PointTransactions(TxnId, GuestId, Type, Amount, BalanceAfter, SourceType, SourceId, IdempotencyKey UNIQUE, CountsTowardGoal, Description, AdminName, ReversalOfId, CreatedAt)`. אינדקס ייחודי מסונן על `(SourceType, SourceId, Type) WHERE SourceType IN ('Submission','AutoMission')`, ואינדקס `(GuestId, CreatedAt DESC)`.
- `Missions(... כל השדות מהאפיון ..., AutoEvent NULL, ConfigJson)`. `AutoEvent`: `GameFinished` / `GameStarted` / `AnswerCorrect`.
- `MissionAssignments(MissionId, GuestId NULL, FamilyId NULL)`, ייחודי על הצירוף, `CHECK` שבדיוק אחד מהם מלא.
- `MissionSubmissions(... מהאפיון ..., MediaKind, MediaKey, LockedBy NVARCHAR(50), LockedUntil, RowVersion)`. אינדקסים `(Status, CreatedAt)`, `(GuestId, MissionId)`.
- `MissionSubmissionReviews`, `ContentPublications`.
- `Notifications(NotificationId, GuestId NULL = לכל המנהלים, Type, Title, Body, Link, ReadAt, CreatedAt)`, אינדקס `(GuestId, ReadAt)`.
- שורות `Settings` לדגלים (כולם `0`) ולהגדרות (שם המטבע, `AdminLockMinutes=5`, מגבלות אורך וגודל).

### `023_points_procs.sql` (שלב א׳)
כל פעולה כספית היא פרוצדורה אחת עם `XACT_ABORT ON` וטרנזקציה אחת:
- `usp_PointsCredit` (פנימית): זיכוי/חיוב לארנק אחד. יוצרת ארנק אם אין (`UPDLOCK, HOLDLOCK`), `UPDATE ... WHERE Balance - Reserved >= @x` לחיוב, בדיקת `@@ROWCOUNT`, `BalanceAfter` מהארנק הנעול. כפילות לפי `IdempotencyKey` מחזירה `Status='Duplicate'` עם התנועה המקורית (לא שגיאה).
- `usp_GetMissions @GuestId` (רק פעילות, בחלון הזמן, בקהל היעד, סודיות מוסתרות), `usp_SubmitMission`, `usp_ResubmitMission`, `usp_CancelSubmission`, `usp_GetMyWallet`, `usp_GetMyActivity`.
- `usp_PointsGrantAuto @Event, @GuestId`: לכל משימת `Auto` פעילה של האירוע. מפתח `auto:{MissionId}:{GuestId}`.
- `usp_PointsSyncAuto`: מעניקה למי שסיים משחק ולא קיבל (רשת ביטחון, ראו 6).
- מנהל: `usp_AdminSubmissionQueue`, `usp_AdminSubmissionLock`, `usp_AdminSubmissionDecide` (אישור / תיקון / דחייה, כולל אישור מרוכז מ־JSON), `usp_AdminSubmissionPublish`, `usp_AdminPointsBonus`, `usp_AdminPointsAdjust`, `usp_AdminPointsReverse`, `usp_AdminSaveMission`, `usp_AdminDuplicateMission`, `usp_AdminSetTestGuest`, `usp_AdminResetTestData` (מוחק רק שורות של `IsTest=1`), `usp_AdminPointsDashboard`, `usp_AdminSavePointsSettings`, `usp_GetPointsConfig`.

### `024_rewards_goal.sql` (שלב ב׳)
`Rewards`, `RewardRedemptions`, `PointTransfers`, `FamilyGoals`, `FamilyGoalMilestones` + פרוצדורות. העברה נועלת את שני הארנקים לפי `GuestId` עולה. אבן דרך: `UPDATE ... SET ReachedAt=@now WHERE ReachedAt IS NULL AND Threshold <= @sum` בתוך אותה טרנזקציה, ורק מי שעדכן שורה שולח הודעה.

### `025_auctions_raffles.sql` (שלב ג׳, רק אם מחליטים)
`Auctions`, `AuctionBids`, `Raffles`, `RaffleTickets`, `RaffleDraws`.

## 4. Endpoints (שלב א׳ מסומן ★)

**מוזמן** (`guest`, ובכל קבוצה בדיקת דגל):
- ★ `GET /api/me/wallet`, `GET /api/me/activity` (תנועות + הגשות יחד, עם דפדוף)
- ★ `GET /api/missions`, `GET /api/missions/{id}`
- ★ `POST /api/missions/{id}/submissions` (multipart כשיש קובץ, `IdempotencyKey` בכותרת), `PUT /api/submissions/{id}`, `POST /api/submissions/{id}/cancel`
- ★ `GET /api/submissions/{id}/media` (כתובת חתומה, רק לבעלים או למנהל)
- ★ `GET /api/notifications`, `POST /api/notifications/read`
- ב׳: `GET /api/rewards`, `POST /api/rewards/{id}/redeem`, `GET /api/guests/lookup?q=`, `POST /api/gifts`, `GET /api/goal`, `GET /api/feed`

**מנהל** (`admin`):
- ★ `/api/admin/missions` (GET, POST, PUT, `/{id}/duplicate`, `/{id}/active`)
- ★ `GET /api/admin/submissions?status=&missionId=&guestId=&type=`, `POST .../{id}/lock`, `/approve`, `/revise`, `/reject`, `/bonus`, `/publish`, `POST /api/admin/submissions/bulk-approve`
- ★ `GET /api/admin/points/wallets`, `GET /api/admin/points/{guestId}`, `POST /api/admin/points/adjust`, `POST /api/admin/points/reverse`
- ★ `POST /api/admin/guests/{id}/test`, `POST /api/admin/points/reset-test`
- ★ `GET /api/admin/points/dashboard`, `GET/PUT /api/admin/points/settings`
- ★ `POST /api/admin/broadcast` (הודעה לכולם)
- ב׳: `/api/admin/rewards`, `/api/admin/redemptions` (+ `fulfill`), `/api/admin/goal`, `/api/admin/flash`, `/api/admin/gifts` (אישור הקדשות)
- ג׳: `/api/admin/auctions`, `/api/admin/raffles`

**Hub חדש** `/hubs/points` (מוזמן או מנהל): מוזמן בקבוצה `g:{gid}`, מנהל בקבוצה `admins`. אירועים מהאפיון (סעיף 8), כולם נשלחים אחרי Commit ובלי מטען כבד: הלקוח מושך מחדש. גיבוי Polling כל 25 שניות, ומשיכה מלאה בכל חיבור מחדש ובכל חזרה לאפליקציה.

**מנגנון דגל**: `RouteGroupBuilder.RequireFeature("Missions")` (Endpoint filter שקורא את הדגלים מ־`PointsGate` עם מטמון 5 שניות, כמו `SaveTheDateGate`) → 404.

## 5. Frontend
```
core/points/      points-config.ts (דגלים מתוך ConfigStore), points-live.ts (Hub + חיבור מחדש),
                  wallet-store.ts (יתרה, "בבדיקה", אנימציה), notifications-store.ts
shared/ui/        coin (מטבע זהב עם העין, גדלים), points-burst (ספירה עולה + ניצוץ אחד, כבוי ב־reduced-motion),
                  status-chip (טקסטים רכים לסטטוסים)
features/wallet/  wallet-page.ts (/me): יתרה, נצבר, בבדיקה, משימות זמינות, היסטוריה
features/missions/ missions-page.ts (/missions), mission-page.ts (/missions/:id),
                  inputs/ רישום סוגי קלט: MISSION_INPUTS = { ShortText, LongText, Image, Audio, SongLink, Choice, SimpleConfirm }
                  → רכיב לכל סוג, נטען ב־NgComponentOutlet (לא שרשרת if). טיוטה ב־localStorage.
features/notifications/ notifications-panel (נפתח מפעמון בכותרת)
features/admin/missions/   רשימה + עורך (תצוגה מקדימה כמו בטלפון, כמו בשאלות)
features/admin/approvals/  תור, תצוגה מקדימה מלאה, A/R/X/חצים, בחירה מרובה, תבניות הערה
features/admin/points/     יתרות, היסטוריה, בונוס/תיקון עם סיבה חובה, משתמשי בדיקה
features/admin/settings/   טאב שישי "נקודות" (דגלים והגדרות) באותו פס שמירה
```
- כל הפיצ'רים עצלים, OnPush, Signals, RTL. כשדגל כבוי: אין route (guard מחזיר לבית), אין אריח, אין פעמון.
- **ניווט** (החלטה 11 למטה): בלי טאב שביעי. מטבע קטן עם היתרה בפס העליון → `/me`, ואריח "משימות" בבית.
- הקלטת שמע: `MediaRecorder` עם עצירה ב־60 שניות. ספארי מקליט mp4/aac, כרום webm/opus; שומרים כמו שהם ומציגים נגן רגיל.
- תמונה: הקטנה בצד הלקוח לפני העלאה (1600px JPEG), כדי שבאולם ב־4G זה יעלה מהר. בשרת קידוד מחדש ל־WebP.

## 6. אינטגרציה עם המשחק הקיים
בלי לשנות אף פרוצדורה של המשחק:
1. `usp_SubmitAnswer` / `usp_TimeoutQuestion` כבר מחזירים `IsFinished`. ב־`GameService.AnswerAsync` / `TimeoutAsync`: אם `IsFinished=1` ודגל `Points.Enabled` דלוק, קוראים ל־`IPointsService.GrantAutoAsync("GameFinished", guestId)` **אחרי** שהמשחק סיים את הטרנזקציה שלו. כישלון בנקודות נרשם ללוג ולא מפיל את תשובת המשחק.
2. `GameStarted` מ־`StartAsync`, `AnswerCorrect` (אם תרצה) מתוך אותה תשובה.
3. טלפון כשר: אותה קריאה ב־`PhoneGameService`.
4. רשת ביטחון: `usp_PointsSyncAuto` רצה כל דקה ברקע (וגם כשמישהו פותח את הארנק) ומשלימה למי שסיים ולא קיבל. המפתח לפי `GuestId` ולא לפי `AttemptId`, כך שאיפוס משחק ומשחק חוזר לא מזכים פעמיים.
5. חידון במצגת: בלי זהות, בלי נקודות.

## 7. סיכונים
| סיכון | מה עושים |
|---|---|
| מקביליות על ארנק (לחיצה כפולה, שני טלפונים) | חיוב בתנאי ב־UPDATE, `IdempotencyKey` מהלקוח (נוצר פעם אחת לכל פעולה, נשמר בטיוטה), אינדקס ייחודי מסונן. בדיקת עומס: 50 בקשות מקבילות על ארנק אחד. |
| שני מנהלים על אותו פריט | נעילה בעמודות `LockedBy/LockedUntil` + `RowVersion`, ובהחלטה `UPDLOCK` ובדיקה שהסטטוס עדיין ממתין. **דורש שם מנהל** (ראו החלטה 12). |
| Deadlock בהעברות | נעילת ארנקים לפי `GuestId` עולה, ובדיקה עם שתי העברות הפוכות במקביל. |
| המנהל צוואר בקבוק ביום האירוע | אישור מרוכז, מקלדת, `SimpleConfirm`/`Choice` בלי אישור, מונה חי. כדאי שרוב המשימות עם טקסט חופשי ייפתחו **לפני** האירוע. |
| רשת לא יציבה באולם | טיוטה מקומית, ניסיון חוזר עם אותו מפתח, הקטנת תמונה בלקוח, הודעה ברורה. ה־SW לא שומר אף `/api` חדש. |
| רגרסיה במשחק החי | דגלים כבויים, טבלאות חדשות, קריאת הנקודות עטופה ב־try אחרי שהמשחק סיים. שום פרוצדורה קיימת לא נערכת. |
| שמע מספארי ישן | בדיקה ב־iPhone אמיתי מוקדם. אם יש בעיה: להוריד שמע לשלב ב׳. |
| Azure Files איטי לכתיבה | קבצים קטנים (תמונה מוקטנת, שמע ≤ 2MB). |
| סדר זמנים | שלב א׳ גדול. בלי הקפאה לפני האירוע אין זמן לבדיקות בטלפונים. מומלץ: הקפאה מ־7.1.2027. |
| היפוך תנועה שכבר נוצלה | `Reversal` נכשל אם היתרה הפנויה קטנה מהסכום, והמנהל מקבל הודעה ברורה (לא יוצרים יתרה שלילית). |

## 8. תוכנית מימוש (הערכה בימי עבודה משותפים)
**שלב א׳ (כ־9 ימים), יעד: 13.12.2026**
1. DB: 022 + 023 + סקריפט בדיקת קבלה ב־SQL (כפילות, מקביליות, פרטיות, IsTest). 2 ימים
2. API: Repository, `PointsService`, `MissionsService`, `SubmissionsService`, `PointsGate`, Hub, אחסון הגשות, מגבלות קצב, חיבור למשחק. 2 ימים
3. Web מוזמן: ארנק, משימות, סוגי קלט, התראות, מטבע ואנימציה. 2 ימים
4. Web ניהול: משימות, מרכז אישורים, נקודות, טאב הגדרות. 2 ימים
5. בדיקות: build, טלפון ו־iPad mini, עומס קטן, הדלקה וכיבוי דגלים, תיעוד ב־CLAUDE.md וב־roadmap. יום
→ עוצרים לאישור.

**שלב ב׳ (כ־6 ימים), יעד: 31.12.2026**: חנות + מימוש עם Hold, מתנות + אישור הקדשה, יעד ואבני דרך, סצנות `goal`/`wall` במצגת, משימות בזק.

**שלב ג׳ (כ־6 עד 8 ימים)**: רק אם שלב ב׳ נגמר עד סוף דצמבר. אחרת: רק ייצוא אלבום (יום), אחרי האירוע.

## 9. החלטות שדורשות אישור
| # | החלטה | ההמלצה שלי |
|---|---|---|
| 1 | שם המטבע | "נקודות טובות" |
| 2 | המשחק נותן נקודות? | סכום קבוע על סיום (150), במשימה אוטומטית. לא לפי ציון |
| 3 | דירוג אישי | כבוי |
| 4 | יעד משפחתי | יעד אחד כולל, פילוח למשפחות כבוי |
| 5 | העברה אנונימית | כבוי |
| 6 | הקדשה דורשת אישור | כן |
| 7 | שבת/חג | האירוע ביום חמישי. חלון זמן כללי (`ActiveWindowsJson`) מספיק לסופי השבוע שלפני |
| 8 | כמה מנהלים | 2 עד 3, עם נעילה |
| 9 | יעד 70,000 | לכייל אחרי חזרה |
| 10 | שלב ג׳ | להחליט אחרי שלב ב׳ |
| 11 | ניווט | בלי טאב שביעי: מטבע בפס העליון + אריח בבית |
| 12 | זהות מנהל | שדה "שם" בכניסת מנהל (הסיסמה נשארת אחת). השם נכנס לטוקן, לנעילות ול־Audit |
| 13 | משתמשי בדיקה | עמודה `Guests.IsTest` (תוספת בלבד) |
| 14 | טפסים | Signals כמו בשאר הפרויקט, לא Reactive Forms |
| 15 | שמע בשלב א׳ | כן, אם עובד ב־iPhone בבדיקה ראשונה; אחרת דוחים לב׳ |
