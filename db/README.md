# עין טובה — מסד נתונים (שלב 1)

**לא נבדק מול SQL Server בסביבה שלי — להריץ מקומית ולדווח על שגיאות.**

## הרצה ב־Windows (LocalDB או SQL Express)
1. יצירת מסד: `sqlcmd -S "(localdb)\MSSQLLocalDB" -Q "CREATE DATABASE EinTova"`
   (ל־Express: `-S .\SQLEXPRESS -E`).
2. הרצה לפי הסדר:
   `sqlcmd -S "(localdb)\MSSQLLocalDB" -d EinTova -i 001_schema.sql`, אחר כך `002_procs.sql`, ולבדיקה `003_seed_sample.sql`, ואז `004_timeout.sql` ו־`005_leaderboard_display.sql`, `006_content_procs.sql` (ולבדיקה `007_seed_content_sample.sql`, `008_seed_voice_sample.sql`), `009_admin_settings.sql`, `010_admin_questions.sql`, `011_admin_guests.sql`, `012_admin_content.sql`, `013_admin_reset_all.sql`, `014_photos.sql`, `015_save_the_date.sql` (מצב Save the date, כבוי כברירת מחדל), `016_show_quiz.sql` (החידון במצגת), `020_ai_insights.sql` (תובנות AI: טבלת AiInsights, הגדרות Ai*, מכסות ופרסום; מגדיר מחדש את usp_AdminSaveSettings), `019_dashboard_charts.sql` (נתוני הגרפים של הדשבורד המתקדם: ציר זמן, התפלגות זמנים, מפת חום, רצפים; אינדקסים), `018_dashboard.sql` (מהירות מענה, שובר שוויון לפי מהירות, דשבורד וסיום משחק; מגדיר מחדש את usp_GetLeaderboard ו־usp_GetPublicConfig), `021_show_opening.sql` (פתיחת האירוע במצגת: קריינות, כותרת ושורות ב־Settings), `017_phone_game.sql` (המשחק בטלפון כשר: זמן נוסף, ומגדיר מחדש את usp_NextQuestion / usp_SubmitAnswer / usp_TimeoutQuestion / usp_AdminSaveSettings; שינוי בהן מעכשיו רק כאן), `022_points_core.sql` ו־`023_points_procs.sql` (נקודות ומשימות, שלב א׳: ארנק ויומן תנועות, משימות, הגשות ואישורים, התראות. הכול כבוי עד שמדליקים `PointsEnabled` / `MissionsEnabled`). בדיקות קבלה: `tests/points_acceptance.sql` (יוצר מוזמני בדיקה ומנקה בסוף). `024_points_phase_b.sql` (שלב ב׳: חנות תגמולים עם שריון נקודות, מתנות עם הקדשה באישור, יעד משפחתי ואבני דרך, משימות בזק, קיר תוכן למסך; מגדיר מחדש את fn_GuestMissionState / usp_SubmitMission / usp_AdminSaveMission / usp_GetPointsConfig / הגדרות הנקודות / usp_AdminResetTestData, שינוי בהן מעכשיו רק כאן). בדיקות: `tests/points_phase_b_acceptance.sql`. `025_points_phase_c.sql` (שלב ג׳: מכירה פומבית עם שריון ו־Anti-sniping, הגרלות שנרשמות פעם אחת, תיבות הפתעה, ואלבום ברכות; מגדיר מחדש את פרוצדורות החנות, הדגלים ואיפוס הבדיקה מ־024, שינוי בהן מעכשיו רק כאן). בדיקות: `tests/points_phase_c_acceptance.sql`. `026_points_feed.sql` (הפיד המשפחתי: רק מה שאושר ופורסם ל־Family; בלי שינוי סכמה). בדיקות: `tests/points_feed_acceptance.sql`. `027_show_slides.sql` (מצגת: קריינות לכל שלב, ושקופיות משלכם עם טקסט, תמונה, קריינות או סרטון). בדיקה מהירה: `tests/show_slides_smoke.sql` (בתוך טרנזקציה שמתבטלת). `028_points_admin_cleanup.sql` (מחיקת הגשה עם ביטול הנקודות, ואיפוס מלא של עולם הנקודות). בדיקה: `tests/points_cleanup_smoke.sql` (בתוך טרנזקציה שמתבטלת).

**חשוב:** ב־sqlcmd להוסיף `-I` (או `SET QUOTED_IDENTIFIER ON` בראש הקובץ, כמו בסקריפטים 004 ואילך). בלי זה פרוצדורות שנוגעות ב־Options/Guests נכשלות בגלל האינדקסים המסוננים.
3. בדיקה מהירה (SSMS / Azure Data Studio):
   `EXEC usp_GetPublicConfig; EXEC usp_LoginByCode 'DANA2024'; EXEC usp_StartAttempt 1; EXEC usp_NextQuestion 1;`

## מספר דינמי
- `QuestionCount` — כמה שאלות במשחק (0 = כל הפעילות; נלקחות הראשונות לפי `SortOrder`, וכולם מקבלים אותו סט בסדר אקראי).
- `FactsLabelCount` — המספר שמופיע בכותרת "X דברים שלא ידעתם על אבא". ריק = כמספר השאלות.
- שניהם נערכים ב־`Settings` (בהמשך ממסך הניהול).
