# עין טובה — אפליקציית משחק משפחתית ליום הולדת 70 של אבא

הוראות לעבודה בפרויקט הזה. **לענות למשתמש בעברית.** המשתמש הוא מפתח Angular מנוסה. עבד על Windows (SQL Server Express `ELCHANAN\SQLEXPRESS`, SSMS) ועבר ל־Mac (ראה "פיתוח במק" למטה). הוא מעדיף הוראות קצרות, צעד אחר צעד, ושאלה אחת בין שלב לשלב. לא לכתוב הסברים ארוכים.

## מה בונים
PWA בעברית (RTL) שכל מוזמן פותח בטלפון: משחק "70 עובדות שלא ידעתם על אבא" (חידון), לוח תוצאות חי לפי משפחות, ברכות מצולמות, תוכנית הערב, קולות של אבא (קליפים מוכנים), ומצגת למסך גדול. מסך ניהול דינמי. חייב לעבוד טוב בטלפון, ב־iPad mini ובטאבלטי סמסונג.

## סטאק
- **DB:** SQL Server (גם Azure SQL בהמשך). לוגיקה עסקית בפרוצדורות. סקריפטים ב־`db/` (001 סכמה, 002 פרוצדורות, 003 נתוני דוגמה, 004 סגירת שאלה בזמן, 005 DisplayScore בלוח התוצאות, 006 תוכנית וברכות, 007 דוגמה לתוכנית וברכות, 008 קליפי קול לדוגמה, 009 ניהול: הגדרות וסטטיסטיקה, 010 ניהול שאלות, 011 ניהול מוזמנים, 012 ניהול תוכן, 013 איפוס המשחק לכולם, 014 תמונות "מסע בזמן", 015 מצב Save the date, 016 החידון במצגת, 017 משחק בטלפון כשר, 018 דשבורד ומהירות, 019 נתוני גרפים, 020 תובנות AI, 021 פתיחת האירוע במצגת, 022 נקודות ומשימות: סכמה, 023 נקודות ומשימות: פרוצדורות; בדיקות קבלה ב־`db/tests/points_acceptance.sql`). להריץ סקריפטים ב־sqlcmd רק עם `SET QUOTED_IDENTIFIER ON` בראש הקובץ (יש אינדקסים מסוננים). **רצים ועובדים.**
- **API:** .NET 9 Minimal API + Dapper + JWT (`api/`, פתרון `EinTova.sln` בחמש שכבות, ראה "מבנה `api/`"). **רץ ועובד.** קורא רק לפרוצדורות.
- **Web:** Angular 22 (zoneless, OnPush, Signals, standalone, lazy routes), PWA עם Service Worker (`web/`). קיימים: פתיחה, כניסה, בית, משחק, לוח תוצאות, ברכות, תוכנית, קולות (תמלול + השתקה), אופליין, ניהול, מצגת.
- **אירוח:** באוויר ב־Azure (App Service מאימג' Docker ב־ACR, Azure SQL, Azure Files ל־`/data`, הדומיין `hofman70.co.il`). **שמות המשאבים, איפה כל דבר נשמר ואיך מעלים גרסה: `docs/production.md`** (לקרוא לפני כל עבודה על פרודקשן). הגדרות ממשתני סביבה, T-SQL שרץ גם מקומית וגם ב־Azure SQL.

## החלטות שננעלו (לא לפתוח מחדש בלי לשאול)
- כניסה: קישור אישי עם קוד (`Guests.Code`) + גיבוי במספר טלפון. אין הרשמה עצמית.
- המשחק: כל אחד משחק לבד מהטלפון, **ניסיון אחד בלבד** (נאכף ב־`UNIQUE(GuestId)`). כולם מקבלים אותו סט שאלות בסדר אקראי; סדר התשובות אקראי וקבוע לשחקן.
- טיימר לשאלה **נמדד בשרת** (`ServedAt`); בטלפון רק תצוגה. השרת לא שולח את התשובה הנכונה לפני המענה.
- ניקוד: מספר תשובות נכונות. סיכום לכל משפחה; `LeaderboardRank` = `Total` או `Average`.
- לוח תוצאות חי ותמיד גלוי (רענון כל 5–10 שניות באפליקציה, SignalR רק במצגת, מטמון קצר בשרת).
- מספר השאלות במשחק (`QuestionCount`) והמספר בכותרת "X דברים שלא ידעתם על אבא" (`FactsLabelCount`) דינמיים ונערכים במסך הניהול.
- המשחק נפתח/נסגר דרך `GameMode` (`Always` | `Window` | `Closed`) + כפתור "פתח/סגור עכשיו".
- השאלות נכתבות על ידי המשתמש במסך הניהול (גם ייבוא CSV/Excel). אין הגשת שאלות על ידי המשפחה.
- "ברכות" (במקום "סיפורי חיים"): המשתמש מעלה בעצמו דרך הניהול; תמונות מקטינים אוטומטית ל־WebP; סרטונים כקישור חיצוני (YouTube לא רשום). תצוגה: פיד אנכי (ברירת מחדל).
- קולות של אבא (נוצרו חיצונית, בינה מלאכותית): טבלת `VoiceClips` לפי אירוע (Welcome, GameStart, Correct, Incorrect, GameEnd, Winner), כמה וריאציות לכל אירוע, `VoiceChance` להסתברות ניגון. ניגון רק אחרי לחיצה (מסך הפתיחה משחרר את חסימת האודיו). **חובה:** תמלול על המסך, כפתור השתקה, וסימון "קול שנוצר בבינה מלאכותית".
- אופליין: Service Worker שומר מעטפת, תמונות וקליפי קול. משחק עצמו דורש חיבור.

## עיצוב (סגור): לוגו העין
- לוגו נבחר: עין זהובה + קשת (כחול/שמנת) + "ע׳ין טובה" בכתב יד. נכסים ב־`design/brand/` ו־`web/public/assets/logo/`. **אין לשנות את הלוגו.**
- גרסה לרקע כהה (`*-dark`) באפליקציה; גרסה לרקע בהיר (`*-light`) בהדפסים/רקע שמנת.
- פלטה: חצות `#1E2235`, חצות בהיר `#2F3659`, זהב `#D9B66F`, זהב עמוק `#BE9550`, זהב כהה `#9A7634`, שמנת `#F8F3EA`.
- פונטים: Frank Ruhl Libre (כותרות, מספרים, שעות), Assistant (גוף וממשק). RTL.
- זכוכית נוזלית (liquid glass): `web/src/styles/glass.css` + `tokens.css`. מעבר מרובע־אנימציה: ספרינג `cubic-bezier(.34,1.5,.5,1)`, עדשת זכוכית שנעה על סרגל הטאבים, `rise` מדורג בכניסה, כיבוד `prefers-reduced-motion`. `backdrop-filter` רק במקומות הכרחיים (ביצועים בטלפון ישן).
- מסכים (הדמיות מדויקות ב־`design/reference/`): פתיחה (70 זהב + אבא + לוגו + "בואו נתחיל"), בית (4 אריחים), לוח תוצאות, ברכות, משחק (טיימר, 4 תשובות, "המשך"), תוכנית הערב. סרגל תחתון: בית · תוכנית · ברכות · תמונות · משחק · תוצאות.
- פריסה: טלפון → עמודה עד 560px; ≥744px (iPad mini / טאבלט) עמודה מרכזית 680px ורשת אריחים; ≥1100px מצגת/מסך גדול. לבדוק גם אנכי וגם אופקי.
- תמונת אבא ממורכזת **לפי הראש** (קובץ `father-bust.png`/`father-full.png`, גזירה שקופה). התמונה ברזולוציה נמוכה (900px) — להחליף במקור גבוה לפני הדפסה.

## מבנה `api/` (שכבות, הפרדת אחריות)
- `EinTova.Models` — DTOs, בקשות ותשובות. בלי תלויות.
- `EinTova.DataAccess` — `Repositories/` (Dapper, רק פרוצדורות) + `StoredProcedures.cs` (כל שמות ה־usp). ה־Repositories הם `internal` ונראים רק ל־Business (`InternalsVisibleTo`): ה־Api לא יכול לגשת ל־DB.
- `EinTova.Infrastructure` — `Options/` (JwtOptions, AdminOptions, MediaOptions, PhotosOptions) ו־`Storage/` (קבצים על דיסק).
- `EinTova.Business` — שירות לכל תחום: ממשק ציבורי + מימוש `internal` (Auth, Game, Leaderboard, Content, Admin, Media, Photos, Show). מטמון, טוקנים, עיבוד תמונות. `BusinessRegistration.cs` רושם את השכבה ואת ה־Repositories. לא מכיר HTTP (המצגת דרך `IShowNotifier`).
- `EinTova.Api` — רק HTTP. `Application/` (ApplicationServices, InfrastructureServices, ApplicationBusinessServices, ApplicationMiddleware, ApplicationMappings), `Mapping/` (קובץ לכל תחום, נקודות דקות), `Hubs/` (ShowHub), `Middleware/` (שגיאות במקום אחד). `Program.cs` כ־10 שורות.
- הגדרות: סודות הפיתוח רק ב־`appsettings.Development.json`. בייצור השרת **לא עולה** אם חסר `ConnectionStrings__Db` / `Jwt__Key` / `Admin__Password`, או אם נשאר ערך פיתוח.
- `/health` בודק שהשרת חי וה־DB עונה.
- פריסה: `Dockerfile` (אימג' אחד, Angular ב־wwwroot, נתונים ב־`/data`), `docker-compose.yml` (SQL + אפליקציה, סודות ב־`.env`), `db/setup.ps1` (מסד מאפס, בלי דוגמה; `-Sample` לדוגמה). הוראות ב־`docs/deploy.md`.
- Save the date (נעילה): `SaveTheDateGate` ב־Business (מטמון 5 שניות + שליחת `LockChanged`), `SaveTheDateMiddleware` ב־Api (423 לכל `/api` חוץ מ־config, admin וקבצי תמונות חתומים; מנהל עובר גם עם `X-Admin-Token`), `StateHub` ב־`/hubs/state` בלי הזדהות. בלקוח: `core/save-the-date/LockStore` + `lockGuard`, המסך ב־`features/save-the-date`, הניהול ב־`/admin/save-the-date`. ההוראות המקוריות ב־`save-the-date-kit/`.
- חידון במצגת (למי שאין סמארטפון): סצנת `quiz` ב־`ShowService` (`QuizRun` בזיכרון, `QuizTicker` כל חצי שנייה: סוף זמן → חשיפה, ובמצב אוטומטי → הבאה). השאלות מ־`usp_GetShowQuiz` (אותה בחירה כמו `usp_StartAttempt`), בלי ניקוד. שלט ב־`/admin/show`, מקלדת: 4, ←/→, Enter, A.
- פתיחת האירוע ונגינה במצגת: סצנת `opening` (מקש 0): העין, אחר כך 70 ואבא, שורות לאורך הקריינות וכותרת בסוף; הזמן נלקח מקובץ הקריינות (בלי קובץ: שעון). הגדרות `ShowOpening*` ב־Settings (021, `usp_GetShowOpening` / `usp_AdminSaveShowOpening`), `GET/PUT /api/admin/show/opening`. ברכות במסך: סרטון YouTube (IFrame API) או קישור ישיר ל־mp4/webm מתנגן עם קול עד הסוף ורק אז עוברים (`ShowVideo`). ב־`ShowState`: `greetingId`/`greetingCue` (בחירת ברכה מהשלט, `POST /show/greeting`), `paused` ו־`cue` (`POST /show/media` play/pause/restart). מקלדת: רווח עצירה, R מההתחלה. קבצי קול עד 25MB.
- משחק בטלפון כשר (ימות המשיח, שלוחת API): `GET/POST /api/ivr?key=Ivr__Key` (ריק = כבוי). `PhoneGameService` + `Yemot` ב־Business/Phone. זיהוי לפי `ApiPhone`, ואם לא מוכר מקלידים את הטלפון (ph1..ph3). משתנה לכל שאלה (a1, a2...) כי ימות שולחת בכל בקשה את כל ההקשות. אותן פרוצדורות של המשחק; `Attempts.ExtraSec` = זמן נוסף בטלפון (`IvrExtraSec`). 017 מגדיר מחדש את הפרוצדורות של 002/004/009.
- דשבורדים ומהירות: זמן מענה = AnsweredAt פחות ServedAt (רק באפליקציה; טלפון כשר לא נמדד). `fn_AttemptStats` + `fn_FamilyStandings` (018) הם המקור לדירוג: ניקוד, ובשוויון המהיר קודם (גם ב־usp_GetLeaderboard). `usp_GetDashboard` (סיכום, משפחות, שחקנים, שאלות). מנהל: `/admin/dashboard` (רענון 3 שניות) עם "סיום המשחק ופרסום" (`usp_AdminSetResultsPublished`: סוגר את המשחק + `ResultsPublished=1`). אורחים: `/results` (`/api/results`, 404 עד הפרסום), אריח בבית; מצגת: סצנת `stats` (מקש 5, רק אחרי פרסום). הרכיב המשותף: `features/dashboard/ui/dashboard-view`.
- דשבורד מתקדם (גרפים, לפי `dashboard-spec.md`): מאחורי מתג במסך הדשבורד (נשמר ב־localStorage `eintova.dashV2`). `GET /api/admin/dash` = `usp_GetDashboard` + `usp_GetDashboardCharts` (019), מטמון 3 שניות. עדכון חי: `DashboardSignal.Touch()` בכל התחלה/תשובה/פרסום → `DashboardPulse` (לכל היותר פעם ב־1.5 שניות) → `DashboardHub` (`/hubs/dashboard`, מנהל) אירוע `changed`; הלקוח מושך מחדש אחרי 1.5 שניות, וגיבוי כל 20 שניות. בלקוח: `features/dashboard/charts` (משותף: `DashV2` עם `admin`, `CHARTS_SOURCE` = מנהל חי או אורחים; ECharts 5.5.1 מודולרי ונטען רק כשיש גרף, `chart-theme.ts`, צבע משפחה קבוע לפי FamilyId, `dash-model.ts` לחישובים). אחרי הפרסום: אורחים ב־`/results` (`/api/results/full`, רק מי ששיחק), ובמצגת סצנת `stats` = שלוש שקופיות מתחלפות (14 שניות). שלב ב׳ (תובנות AI) קיים, ראה למטה.
- תובנות AI: `IInsightsClient` ב־Infrastructure/Ai (`GeminiInsightsClient`, `FakeInsightsClient` לפיתוח, `DisabledInsightsClient`), נבחר לפי `AI__Provider`; מודלים ו־BaseUrl רק בקונפיג (`appsettings.json`), המפתח רק ב־`AI__ApiKey`. מהירות: `AI:ThinkingLevel=low` (ב־400 ננסה שוב בלי), timeout עובר ישר למודל הגיבוי, נעילה נפרדת לכל סוג (תובנות/שאלה/ברכה), והנתונים מהמטמון של הדשבורד. `InsightsService` (Business/Ai): נתונים מצטברים בלבד (שחקנים "שחקן 1..n" אלא אם `AiIncludePlayerNames`; טקסט השאלות נשלח, לפי החלטת המשתמש), `facts` עם מזהים והראיות נבנות בשרת מהם, מטמון לפי SHA256 של הנתונים (`AiInsights`), תקרה `AiMaxCallsPerHour` ו־`AiMaxQuestionsPerGame`, Busy/Unavailable במקום שגיאה. כבוי כברירת מחדל (`AiEnabled`, בהגדרות). מנהל: `/api/admin/ai/{status,insights,ask,blessing,published}`, בלוק `ai-insights` בטאב הסיכום. עד 3 תובנות מאושרות (`usp_AiSetPublished`): לאורחים `/api/results/insights` (אחרי פרסום התוצאות) ושקופית רביעית במצגת.
- נקודות ומשימות (שלב א׳ של `docs/points-plan.md`, האפיון המלא שם): הכול כבוי עד `PointsEnabled` / `MissionsEnabled` (ב־`/admin/points`), דגל כבוי = 404 (`PointsFeature.RequireFeature`, `PointsGate` מטמון 5 שניות), הדגלים ממוזגים ל־`/api/config` תחת `points`. ארנק = יומן תנועות (`PointTransactions`, אין מחיקה, ביטול בתנועה נגדית), `PointWallets.Balance` הוא מטמון. כל שינוי נקודות דרך `usp_PointsPost` בתוך טרנזקציה (נעילת ארנק, `IdempotencyKey`, אין יתרה שלילית). אישור ≠ פרסום (`Visibility` ברירת מחדל `Private`). נעילת פריט למנהל לפי שם המנהל (שדה "השם שלך" בכניסה, claim `aname`, `TokenService.AdminName`). משימות אוטומטיות מהמשחק: `GameService` קורא ל־`IPointsAutoService` אחרי שהפרוצדורה של המשחק סיימה, ו־`PointsAutoSync` משלים כל דקה (גם לטלפון כשר); פרוצדורות המשחק לא השתנו. קבצי הגשות פרטיים ב־`Submissions__Root` (כתובת חתומה `/api/submissions/{id}/media`). `Guests.IsTest` = משתמש בדיקה (לא בסטטיסטיקה; "איפוס נתוני בדיקה" מוחק רק אותם). Hub: `/hubs/points` (קבוצות `g:{gid}`, `guests`, `admins`, אירועים בלי מטען). מגבלת קצב `guest-write` (20 בדקה לכל מוזמן).
- נקודה חדשה: Repository → שירות ב־Business (ממשק + מימוש, רישום ב־`BusinessRegistration`) → `Mapping/`.

## מבנה `web/` (גישת פיצ'רים)
- `src/app/core/` — שירותים גלובליים (singleton): `auth/` (store, guard, interceptor, models), `config/` (הגדרות ציבוריות), `audio/` (קולות של אבא).
- `src/app/layout/` — מעטפת (`shell`) וסרגל טאבים (`tab-bar`).
- `src/app/features/<name>/` — פיצ'ר לכל מסך: `<name>-page.ts` (default export ל־lazy load), ובתוכו לפי צורך `data/` (API + models), `ui/` (רכיבים פנימיים), `<name>.routes.ts`.
- `src/app/shared/ui/` — רק רכיבים שמשמשים ביותר מפיצ'ר אחד. קיימים: `icon` (אייקוני קו לפי שם), `eye-loader` (ספינר העין שמצמצת, CSS ב־`styles/eye-loader.css`; כל טעינה באפליקציה משתמשת בו, לא בטקסט "טוען…"). `select` (`app-select` / `GlassSelect`: רשימה נפתחת בעיצוב האפליקציה, נפתחת ב־Popover API מעל חלוניות; **לא להשתמש ב־`<select>` של הדפדפן**, בחלונות הוא נפתח לבן).
- ניהול (`features/admin/layout/admin-shell.ts`): תפריט צד ימני מ־1024px (אפשר לכווץ לאייקונים, נשמר ב־localStorage `eintova.adminNavCollapsed`), ומתחת לזה כפתור תפריט שפותח `<dialog>`. כל הדפים באותו רוחב (כל השטח שליד התפריט, עד 1720px); דף עם כרטיסים מנצל את הרוחב בגריד של שני טורים במסך רחב (Save the date, מצגת). בהגדרות כל הגדרה היא אריח (`.tile`: `.meta` עם שם והסבר, `.control` שממלא את האריח) בתוך `.tiles` (auto-fit, מינימום 300px), כמו כפתורי המצגת, כדי שהתוכן לא ייצמד לצד אחד. פס הטאבים דביק מתחת לפס העליון (`--admin-top-h` מהמעטפת). מראה משותף לניהול (זכוכית רגועה, בלי ברק רץ, כותרות זהב) ב־`web/src/styles/admin.scss`, בתוך `app-admin-shell` בלבד. `--admin-nav-w` לפסים צפים, `--status-ok/warn/error` לצבעי מצב (תמיד עם טקסט או אייקון). הגדרות: חמישה טאבים עם טיוטה אחת ופס שמירה אחד (`position: sticky`); כל הלוחות נשארים טעונים (`hidden`), ושגיאת שמירה עוברת לטאב של השדה.
- `src/styles/` — `tokens.css`, `glass.css`. `public/assets/` — לוגו ותמונות.
- נקודות ומשימות בלקוח: `core/points/` (`PointsApi`, `PointsLive` חיבור חי + משיכה כל 25 שניות, `WalletStore`, `pointsGuard`), `layout/points-chip` (מטבע + פעמון התראות בפינה), `features/wallet` (`/me`), `features/missions` (`/missions`, `/missions/:id`; סוגי קלט ב־`inputs/registry.ts`, רכיב לכל סוג, טיוטה ומפתח הגשה ב־localStorage `eintova.missionDraft.{id}`). `shared/ui/coin` (המטבע), `shared/ui/count-up`. ניהול: `/admin/missions`, `/admin/approvals` (מקלדת A/R/X/חצים), `/admin/points` (סיכום, יתרות, הדלקה והגדרות).
- ה־Service Worker פועל רק ב־build של production. לבדיקה: `dotnet run --project api/EinTova.Api --urls http://localhost:5080 -- --webroot <web/dist/eintova-web/browser>` (כך גם יעבוד באירוע: ה־API מגיש את האפליקציה). הדפדפן המובנה של Claude לא תומך ב־SW, לבדוק ב־Chrome.
- קבצים שמועלים בניהול: `Media__Root` (ברירת מחדל `api/EinTova.Api/media/`, לא ב־git), מוגשים ב־`/media`. בפיתוח `proxy.conf.json` מעביר גם `/media` ו־`/hubs` (WebSocket) ל־5080. תמונות: SkiaSharp (לא ImageSharp: גרסה 4 דורשת רישיון ו־3.1 עם פגיעויות).
- תמונות "מסע בזמן" (`PhotoService`, `PhotoProcessor`, `PhotoUrls` ב־Business; `DiskPhotoStorage` ב־Infrastructure): בתיקייה `Photos__Root` (ברירת מחדל `api/EinTova.Api/photos-data/`, לא ב־git), **לא** תחת `/media`. מוגשות דרך `/api/photos/{id}/{size}` עם כתובת חתומה (HMAC, תוקף ~יומיים; `k=g` רק שפורסמו, `k=a` מנהל כולל מקור). כל קובץ מקודד מחדש (בלי EXIF/GPS). HEIC עוד לא נתמך (שלב ב׳).
- כל רכיב `OnPush` + Signals, בלי zone.js. קריאות API יחסיות (`/api/...`); בפיתוח `proxy.conf.json` → `localhost:5080`.
- שמות קבצים לפי מדריך הסגנון החדש: `login-page.ts` / `LoginPage`, `auth-store.ts` / `AuthStore`.

## מצב נוכחי ומה הבא
ראה `docs/roadmap.md`. ניהול נבנה בפרוסות: 1) כניסה + הגדרות + מצב משחק (קיים, `/admin`, סיסמת פיתוח `dev-admin`, בייצור `Admin__Password`). 2) שאלות (קיים). 3) מוזמנים ומשפחות (קיים). 4) תוכן + העלאות (קיים). 5) מצגת `/show` + שלט `/admin/show` (קיים). האפליקציה באוויר (ראה `docs/production.md`, כולל המצב העדכני). הצעד הבא: בדיקות בטלפונים אמיתיים.

## פיתוח במק
- SQL Server 2025 (מופע ברירת מחדל) רץ במכונה וירטואלית של Parallels בשם "Windows 11": `10.211.55.3,1433`, TCP פעיל, אותנטיקציה משולבת, כלל חומת אש "SQL Server 1433". משתמש פיתוח `eintova_dev` (db_owner על `EinTova`).
- מחרוזת החיבור ב־user-secrets (`UserSecretsId` = `eintova-api-dev` ב־`EinTova.Api.csproj`), לא ב־`appsettings.Development.json` (שם נשארה ההגדרה של Windows).
- במק מותקן רק .NET 11, לכן מריצים: `ASPNETCORE_ENVIRONMENT=Development DOTNET_ROLL_FORWARD=Major dotnet run --project api/EinTova.Api --no-launch-profile --urls http://localhost:5080`. האפליקציה: `cd web && npm start`.
- אין sqlcmd במק. סקריפטים רצים בתוך המכונה: `prlctl exec "Windows 11" --current-user` עם ה־sqlcmd שלה, והקבצים מ־`\\Mac\Home\Documents\Ein-Tova\db\`.

## כללים
- Git ופריסה: commit/push רק כשהמשתמש מבקש, ה־push כ־`Elchanan1297` מהטרמינל שלו. אחרי push ל־ACR המשתמש עושה Restart בפורטל, ואז בודקים `/health`. פרטים ב־`docs/production.md`.
- לא לכתוב לוגיקת משחק/ניקוד ב־API או ב־Angular: היא בפרוצדורות.
- שינוי סכמה = סקריפט חדש ממוספר ב־`db/` (לא לערוך את 001/002 אחרי שרצו, חוץ מתיקון באג — ואז לציין).
- כל מחרוזת חיבור/מפתח ממשתני סביבה; `appsettings.json` רק ערכי פיתוח.
- לפני סיום משימה: להריץ build, ולבדוק במסכים בגדלי טלפון ואייפד מיני.
- לא לשמור סודות בקוד. מפתח JWT בפיתוח בלבד.
- טקסט באפליקציה: בלי מקפים ארוכים (— / –) ובלי ניסוחים "של AI". משפטים קצרים וטבעיים בעברית.
- פונטים אחידים: Frank Ruhl רק לכותרות (h1/h2) ולמספרים גדולים עומדים לבד (70, ציון, נתוני פתיחה). כל השאר, כולל מספרים בתוך ממשק (אחוזים, טיימר, אותיות תשובה), ב־Assistant.
