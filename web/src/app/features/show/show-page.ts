import { ChangeDetectionStrategy, Component, DOCUMENT, DestroyRef, computed, effect, inject, signal, untracked } from '@angular/core';
import { VoicePlayer } from '../../core/audio/voice-player';
import { ShowApi } from './data/show-api';
import { GoalScene } from './scenes/goal-scene';
import { GreetingsScene } from './scenes/greetings-scene';
import { WallScene } from './scenes/wall-scene';
import { AuctionScene } from './scenes/auction-scene';
import { RaffleScene } from './scenes/raffle-scene';
import { SceneNarration } from './scenes/scene-narration';
import { SlideScene } from './scenes/slide-scene';
import { LeaderboardScene } from './scenes/leaderboard-scene';
import { OpeningScene } from './scenes/opening-scene';
import { QuizScene } from './scenes/quiz-scene';
import { StatsScene } from './scenes/stats-scene';
import { WelcomeScene } from './scenes/welcome-scene';
import { WinnerScene } from './scenes/winner-scene';
import { ShowStore } from './show-store';

/**
 * מסך המצגת (מחשב מחובר למקרן/טלוויזיה). מה שמוצג נשלט מהניהול, או מהמקלדת:
 * 0 פתיחת האירוע (קריינות) · 1 פתיחה · 2 לוח תוצאות · 3 ברכות · 4 חידון · 5 סטטיסטיקות (אחרי סיום המשחק) · 6 יעד משפחתי · 7 קיר ברכות · 8 מכירה פומבית · 9 הגרלה · W הכרזת זוכה · F מסך מלא
 * שקופיות משלכם (טקסט, תמונה, קריינות, סרטון): מהשלט בלבד
 * רווח עצירה/המשך (קריינות או סרטון) · R מההתחלה
 * בחידון: ← השאלה הבאה · → הקודמת · Enter חשיפת התשובה · A אוטומטי
 */
@Component({
  selector: 'app-show-page',
  imports: [OpeningScene, WelcomeScene, LeaderboardScene, GreetingsScene, WinnerScene, QuizScene, StatsScene, GoalScene, WallScene, AuctionScene, RaffleScene, SlideScene, SceneNarration],
  providers: [ShowStore],
  templateUrl: './show-page.html',
  styleUrl: './show-page.scss',
  host: { '(document:keydown)': 'onKey($event)' },
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class ShowPage {
  protected readonly show = inject(ShowStore);
  private readonly api = inject(ShowApi);
  private readonly voice = inject(VoicePlayer);
  private readonly document = inject(DOCUMENT);

  protected readonly started = signal(false);
  protected readonly error = signal<string | null>(null);
  private lastWinner: string | null = null;

  constructor() {
    inject(DestroyRef).onDestroy(() => clearInterval(this.clock));
    // אבן דרך: החגיגה נשארת 10 שניות מעל כל סצנה
    effect(() => {
      if (!this.show.milestone()) return;
      clearTimeout(this.milestoneTimer);
      this.milestoneTimer = setTimeout(() => this.show.milestone.set(null), 10_000);
    });
    // קריינות של השלב: מתחילה מחדש כשהסצנה מתחלפת או ב"מההתחלה" (לא בבחירת ברכה / פריט בקיר)
    effect(() => {
      const s = this.show.state();
      if (!s) return;
      const sceneChanged = s.scene !== this.prevScene;
      const restart = !sceneChanged && s.cue !== this.prevCue && s.greetingCue !== s.cue && s.wallCue !== s.cue;
      this.prevScene = s.scene;
      this.prevCue = s.cue;
      if (sceneChanged || restart) untracked(() => this.narrationRun.update((n) => n + 1));
    });
    // בכל הכרזה חדשה: הקול של אבא (אם יש קליפ), עם תמלול. אם יש קריינות להכרזה: אחריה
    effect(() => {
      const s = this.show.state();
      if (!this.started() || this.narrating() || s?.scene !== 'winner' || s.changedAt === this.lastWinner) return;
      this.lastWinner = s.changedAt;
      const clip = this.show.randomWinnerClip();
      if (clip) setTimeout(() => void this.voice.playClip(clip.fileUrl, clip.transcript), 1200);
    });
  }

  /** הפתיחה והשקופיות נבנות מחדש בכל "מההתחלה"; השאר רק כשהסצנה מתחלפת */
  protected readonly sceneKey = computed(() => {
    const s = this.show.state();
    if (s?.scene === 'opening') return `opening:${s.cue}`;
    if (s?.scene === 'slide') return `slide:${s.slideId}:${s.cue}`;
    return this.show.scene();
  });

  /** קריינות לשלב הנוכחי (לפתיחה ולשקופיות יש קריינות משלהן) */
  protected readonly narration = computed(() => {
    const scene = this.show.scene();
    return scene === 'opening' || scene === 'slide' ? null : (this.show.narrations().get(scene) ?? null);
  });
  /** עולה בכל כניסה לשלב / "מההתחלה": הקריינות נבנית מחדש */
  protected readonly narrationRun = signal(0);
  /** הריצה שהקריינות שלה כבר נגמרה */
  protected readonly narrationDoneRun = signal(-1);
  /** קריינות מתנגנת עכשיו: הברכות מחכות לה, והקול של אבא בהכרזה בא אחריה */
  protected readonly narrating = computed(() => !!this.narration() && this.narrationDoneRun() !== this.narrationRun());
  private prevScene = '';
  private prevCue = -1;

  /** משימת בזק פעילה: פס קטן בתחתית המסך עם ספירה לאחור */
  protected readonly now = signal(Date.now());
  protected readonly flash = computed(() => {
    const now = this.now();
    return this.show.points()?.flash.find((f) => Date.parse(f.closesAt + 'Z') > now) ?? null;
  });
  protected readonly flashLeft = computed(() => {
    const f = this.flash();
    if (!f) return '';
    const s = Math.max(0, Math.round((Date.parse(f.closesAt + 'Z') - this.now()) / 1000));
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  });
  private readonly clock = setInterval(() => this.now.set(Date.now()), 1000);
  private milestoneTimer: ReturnType<typeof setTimeout> | undefined;

  /** יש מה לעצור / להתחיל מחדש: פתיחה, ברכות, שקופית, או שלב עם קריינות */
  private hasMedia(): boolean {
    const scene = this.show.scene();
    return scene === 'opening' || scene === 'greetings' || scene === 'slide' || !!this.narration();
  }

  private inQuiz(): boolean {
    return this.show.scene() === 'quiz';
  }

  /** לחיצה אחת בתחילת הערב: מסך מלא ושחרור האודיו */
  protected start(): void {
    this.voice.unlock();
    this.lastWinner = this.show.state()?.changedAt ?? null; // לא לנגן הכרזה ישנה
    this.started.set(true);
    void this.document.documentElement.requestFullscreen?.().catch(() => undefined);
  }

  protected async onKey(e: KeyboardEvent): Promise<void> {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    try {
      switch (e.code) {
        case 'Digit0': await this.api.setScene('opening'); break;
        case 'Space': {
          if (!this.hasMedia()) return;
          e.preventDefault();
          await this.api.media(this.show.state()?.paused ? 'play' : 'pause');
          break;
        }
        case 'KeyR': if (this.hasMedia()) await this.api.media('restart'); else return; break;
        case 'Digit1': await this.api.setScene('welcome'); break;
        case 'Digit2': await this.api.setScene('leaderboard'); break;
        case 'Digit3': await this.api.setScene('greetings'); break;
        case 'Digit4': await this.api.setScene('quiz'); break;
        case 'Digit5': await this.api.setScene('stats'); break;
        case 'Digit6': await this.api.setScene('goal'); break;
        case 'Digit7': await this.api.setScene('wall'); break;
        case 'Digit8': await this.api.setScene('auction'); break;
        case 'Digit9': await this.api.setScene('raffle'); break;
        // RTL: שמאלה = קדימה
        case 'ArrowLeft': if (this.inQuiz()) await this.api.quiz('next'); else return; break;
        case 'ArrowRight': if (this.inQuiz()) await this.api.quiz('prev'); else return; break;
        case 'Enter': if (this.inQuiz()) await this.api.quiz('reveal'); else return; break;
        case 'KeyA': if (this.inQuiz()) await this.api.quizAuto(!this.show.state()?.quiz?.auto); else return; break;
        case 'KeyW': await this.api.announceWinner(); break;
        case 'KeyF':
          if (this.document.fullscreenElement) await this.document.exitFullscreen();
          else await this.document.documentElement.requestFullscreen();
          break;
        default: return;
      }
      this.error.set(null);
    } catch {
      this.error.set(e.code === 'KeyW' ? 'עוד אין משפחה שסיימה את המשחק.' : e.code === 'Digit4' ? 'אין שאלות פעילות.' : e.code === 'Digit5' ? 'הסטטיסטיקות יוצגו אחרי סיום המשחק בניהול.' : 'הפעולה נכשלה.');
      setTimeout(() => this.error.set(null), 3000);
    }
  }
}
