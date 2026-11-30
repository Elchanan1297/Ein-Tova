import { ChangeDetectionStrategy, Component, DOCUMENT, DestroyRef, computed, effect, inject, signal, untracked } from '@angular/core';
import { VoicePlayer } from '../../core/audio/voice-player';
import { MusicMedia } from './data/music-media';
import { MusicCommand, ShowApi, ShowState } from './data/show-api';
import { GENERAL_KEYS, SCENE_KEYS, musicNextLabel, sceneKeys } from './show-keys';
import { MusicScene } from './scenes/music-scene';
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
 * מסך המצגת (מחשב מחובר למקרן/טלוויזיה). מה שמוצג נשלט מהניהול (מצגת), או מהמקלדת כאן.
 * כל הקיצורים ב־show-keys.ts: H פותח חלון עם כולם, ופס קטן למטה מראה את המקשים של המסך הנוכחי
 * (מופיע אחרי לחיצה או תזוזת עכבר ונעלם לבד). אחרי כל מקש מופיע אישור קצר של מה שקרה.
 */
@Component({
  selector: 'app-show-page',
  imports: [OpeningScene, WelcomeScene, LeaderboardScene, GreetingsScene, WinnerScene, QuizScene, StatsScene, GoalScene, WallScene, AuctionScene, RaffleScene, SlideScene, SceneNarration, MusicScene],
  providers: [ShowStore, MusicMedia],
  templateUrl: './show-page.html',
  styleUrl: './show-page.scss',
  host: { '(document:keydown)': 'onKey($event)', '(document:mousemove)': 'poke()' },
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class ShowPage {
  protected readonly show = inject(ShowStore);
  private readonly api = inject(ShowApi);
  private readonly voice = inject(VoicePlayer);
  private readonly document = inject(DOCUMENT);

  protected readonly started = signal(false);
  /** המצגת הופעלה בחלון אחר (באותו מחשב): כאן הקול והסרטונים כבויים, כדי שלא ינגנו פעמיים */
  protected readonly elsewhere = signal(false);
  private readonly tabId = Math.random().toString(36).slice(2);
  private readonly channel = typeof BroadcastChannel === 'undefined' ? null : new BroadcastChannel('eintova-show');
  /** הודעה קצרה בפינה: מה קרה אחרי מקש, או למה לא */
  protected readonly toast = signal<{ ok: boolean; text: string } | null>(null);
  private toastTimer: ReturnType<typeof setTimeout> | undefined;
  /** חלון כל הקיצורים (H) */
  protected readonly help = signal(false);
  /** פס המקשים של המסך הנוכחי: מופיע אחרי לחיצה / עכבר ונעלם אחרי 5 שניות */
  protected readonly hintOn = signal(false);
  private hintTimer: ReturnType<typeof setTimeout> | undefined;
  protected readonly sceneKeysList = SCENE_KEYS;
  protected readonly generalKeys = GENERAL_KEYS;
  protected readonly keys = computed(() =>
    sceneKeys(this.show.scene(), { musicPhase: this.show.state()?.music?.phase, hasNarration: !!this.narration() }),
  );
  private lastWinner: string | null = null;
  private winnerTimer: ReturnType<typeof setTimeout> | undefined;

  constructor() {
    inject(DestroyRef).onDestroy(() => {
      clearInterval(this.clock);
      clearTimeout(this.winnerTimer);
      this.voice.stop();
      this.channel?.close();
    });
    // חלון אחר לחץ "התחלת המצגת": הוא המסך, וכאן משתתקים
    if (this.channel) this.channel.onmessage = (m: MessageEvent<{ claim?: string }>) => {
      if (!m.data?.claim || m.data.claim === this.tabId || !this.started()) return;
      this.started.set(false);
      this.elsewhere.set(true);
      this.voice.stop();
    };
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
      let restart = !sceneChanged && s.cue !== this.prevCue && s.greetingCue !== s.cue && s.wallCue !== s.cue;
      // בגמר: "מההתחלה" שייך לשיר. הקריינות מתחילה רק בכל כניסה חדשה למסך המעבר
      if (s.scene === 'music') {
        const intro = s.music?.phase === 'Intro' ? s.music.seq : null;
        restart = intro != null && intro !== this.prevIntro && !sceneChanged;
        if (intro != null) this.prevIntro = intro;
      }
      this.prevScene = s.scene;
      this.prevCue = s.cue;
      // כניסה לשלב מתחלפת מיד דרך sceneEntry; כאן רק "מההתחלה"
      if (restart) untracked(() => this.narrationRun.update((n) => n + 1));
    });
    // בכל הכרזה חדשה: הקול של אבא (אם יש קליפ), עם תמלול. אם יש קריינות להכרזה: אחריה
    effect(() => {
      const s = this.show.state();
      if (!this.started() || this.narrating() || s?.scene !== 'winner' || s.changedAt === this.lastWinner) return;
      this.lastWinner = s.changedAt;
      const clip = this.show.randomWinnerClip();
      clearTimeout(this.winnerTimer);
      if (clip) this.winnerTimer = setTimeout(() => {
        if (this.show.scene() === 'winner' && this.lastWinner === this.show.state()?.changedAt) void this.voice.playClip(clip.fileUrl, clip.transcript);
      }, 1200);
    });
    // יוצאים מההכרזה: הקול של אבא נעצר (לא ממשיך מתחת למסך הבא)
    effect(() => {
      if (this.show.scene() === 'winner') return;
      untracked(() => {
        clearTimeout(this.winnerTimer);
        this.voice.stop();
      });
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
    // בגמר: הקריינות רק במסך המעבר (נעצרת כשהשאלה הראשונה מתחילה)
    if (scene === 'music' && this.show.state()?.music?.phase !== 'Intro') return null;
    return scene === 'opening' || scene === 'slide' ? null : (this.show.narrations().get(scene) ?? null);
  });
  /** עולה בכל כניסה לשלב / "מההתחלה": הקריינות נבנית מחדש */
  protected readonly narrationRun = signal(0);
  /** עולה מיד בכל מעבר שלב (בלי לחכות ל־effect), כדי שלא תתנגן לרגע הקריינות של השלב הקודם */
  private entry = 0;
  private entryScene = '';
  private readonly sceneEntry = computed(() => {
    const scene = this.show.scene();
    if (scene !== this.entryScene) {
      this.entryScene = scene;
      this.entry++;
    }
    return this.entry;
  });
  /** מזהה של הקריינות הנוכחית: שלב, "מההתחלה" והקובץ. מזהה חדש = נגן חדש (הקודם נעצר) */
  protected readonly narrationKey = computed(() => `${this.sceneEntry()}:${this.narrationRun()}:${this.narration()?.audioUrl ?? ''}`);
  protected readonly narrationDoneKey = signal('');
  /** הריצה שהקריינות שלה כבר נגמרה */

  /** קריינות מתנגנת עכשיו: הברכות מחכות לה, והקול של אבא בהכרזה בא אחריה */
  protected readonly narrating = computed(() => !!this.narration() && this.narrationDoneKey() !== this.narrationKey());
  private prevScene = '';
  private prevIntro = -1;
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

  private inMusic(): boolean {
    return this.show.scene() === 'music';
  }

  private music(c: MusicCommand): Promise<unknown> {
    return this.api.music(c);
  }

  /** לחיצה אחת בתחילת הערב: מסך מלא ושחרור האודיו */
  protected start(): void {
    this.voice.unlock();
    this.elsewhere.set(false);
    this.channel?.postMessage({ claim: this.tabId });
    this.lastWinner = this.show.state()?.changedAt ?? null; // לא לנגן הכרזה ישנה
    this.started.set(true);
    void this.document.documentElement.requestFullscreen?.().catch(() => undefined);
  }

  /** תזוזת עכבר / מקש: מראה את פס המקשים לכמה שניות */
  protected poke(): void {
    if (!this.started()) return;
    this.hintOn.set(true);
    clearTimeout(this.hintTimer);
    this.hintTimer = setTimeout(() => this.hintOn.set(false), 5000);
  }

  private say(text: string, ok = true): void {
    this.toast.set({ ok, text });
    clearTimeout(this.toastTimer);
    this.toastTimer = setTimeout(() => this.toast.set(null), ok ? 1800 : 3500);
  }

  protected async onKey(e: KeyboardEvent): Promise<void> {
    if (e.ctrlKey || e.metaKey || e.altKey || e.repeat) return;
    const target = e.target as HTMLElement | null;
    if (target?.closest('input, textarea, [contenteditable]')) return;
    if (e.code === 'KeyH' || e.key === '?') {
      this.help.update((v) => !v);
      return;
    }
    if (e.code === 'Escape') {
      this.help.set(false);
      return;
    }
    this.poke();
    let done: string | null;
    try {
      done = await this.handle(e);
    } catch (err) {
      this.say(this.failText(e, err), false);
      return;
    }
    if (done) this.say(done);
  }

  /** מבצע את המקש. מחזיר מה קרה (לאישור על המסך), או null כשהמקש לא שייך לכאן */
  private async handle(e: KeyboardEvent): Promise<string | null> {
    const s = this.show.state();
    const scene = this.show.scene();
    if (scene === 'music') {
      const phase = s?.music?.phase ?? 'Idle';
      switch (e.code) {
        case 'Enter':
        case 'NumpadEnter':
        case 'ArrowLeft': {
          // Enter = הצעד הבא. ← לא מדלג על שאלה פתוחה (קודם חושפים)
          if (phase === 'Asking' && e.code === 'ArrowLeft') return this.fail('קודם חושפים את התשובה (Enter)');
          const label = musicNextLabel(phase);
          await this.music(phase === 'Asking' ? 'reveal' : 'next');
          return label;
        }
        case 'Space':
          e.preventDefault();
          await this.music(s?.paused ? 'resume' : 'pause');
          return s?.paused ? 'ממשיכים' : 'עצירה';
        case 'KeyR': await this.music('replay'); return 'השיר מההתחלה';
        case 'KeyI': await this.music('intro'); return 'מסך המעבר';
        case 'KeyE': await this.music('end'); return 'הגמר הסתיים';
      }
    }
    switch (e.code) {
      case 'KeyM': await this.api.music('show'); return 'גמר מוזיקלי';
      case 'KeyS': return this.stepSlide(e.shiftKey ? -1 : 1);
      case 'KeyW': await this.api.announceWinner(); return 'הכרזת זוכה';
      case 'KeyF':
        if (this.document.fullscreenElement) await this.document.exitFullscreen();
        else await this.document.documentElement.requestFullscreen();
        return null;
      case 'Space':
        if (!this.hasMedia()) return null;
        e.preventDefault();
        await this.api.media(s?.paused ? 'play' : 'pause');
        return s?.paused ? 'ממשיכים' : 'עצירה';
      case 'KeyR':
        if (!this.hasMedia()) return null;
        await this.api.media('restart');
        return 'מההתחלה';
    }
    const digit = /^(?:Digit|Numpad)(\d)$/.exec(e.code)?.[1];
    if (digit != null) {
      const k = SCENE_KEYS.find((x) => x.key === digit)!;
      await this.api.setScene(SCENE_BY_DIGIT[+digit]);
      return k.label;
    }
    if (scene === 'quiz') {
      switch (e.code) {
        // RTL: שמאלה = קדימה
        case 'ArrowLeft': await this.api.quiz('next'); return 'השאלה הבאה';
        case 'ArrowRight': await this.api.quiz('prev'); return 'השאלה הקודמת';
        case 'Enter': case 'NumpadEnter': await this.api.quiz('reveal'); return 'חשיפת התשובה';
        case 'KeyA': {
          const on = !s?.quiz?.auto;
          await this.api.quizAuto(on);
          return on ? 'אוטומטי פועל' : 'אוטומטי כבוי';
        }
      }
    }
    if (scene === 'greetings' && (e.code === 'ArrowLeft' || e.code === 'ArrowRight')) return this.stepGreeting(s, e.code === 'ArrowLeft' ? 1 : -1);
    return null;
  }

  /** השקופית הבאה / הקודמת (רק פעילות, לפי הסדר בניהול). מחוץ לשקופיות: הראשונה */
  private async stepSlide(dir: 1 | -1): Promise<string> {
    const list = this.show.slides().filter((x) => x.isActive);
    if (!list.length) return this.fail('אין שקופיות. מוסיפים בניהול, מצגת.');
    const s = this.show.state();
    const at = s?.scene === 'slide' ? list.findIndex((x) => x.slideId === s.slideId) : -1;
    const next = at < 0 ? (dir > 0 ? 0 : list.length - 1) : at + dir;
    if (next < 0 || next >= list.length) return this.fail(dir > 0 ? 'זו השקופית האחרונה' : 'זו השקופית הראשונה');
    await this.api.showSlide(list[next].slideId);
    return `שקופית ${next + 1} מתוך ${list.length}`;
  }

  private async stepGreeting(s: ShowState | null, dir: 1 | -1): Promise<string> {
    const list = this.show.greetings().filter((g) => g.greetingId != null);
    if (!list.length) return this.fail('אין ברכות פעילות');
    const at = list.findIndex((g) => g.greetingId === s?.greetingId);
    const next = (Math.max(at, dir > 0 ? -1 : 0) + dir + list.length) % list.length;
    await this.api.showGreeting(list[next].greetingId);
    return `ברכה של ${list[next].senderName}`;
  }

  /** מקש שלא אפשר כרגע: הודעה בלבד, בלי שגיאה */
  private fail(text: string): string {
    this.say(text, false);
    return '';
  }

  private failText(e: KeyboardEvent, err: unknown): string {
    const status = (err as { error?: { status?: string } })?.error?.status;
    if (this.inMusic()) {
      if (status === 'NoMore') return 'אין עוד שאלות בגמר. W להכרזת זוכה.';
      if (status === 'NotAsking') return 'אין שאלה פתוחה.';
      if (status === 'AlreadyRevealed') return 'השאלה כבר נחשפה.';
    }
    if (status === 'Disabled' || e.code === 'KeyM') return 'הגמר המוזיקלי כבוי (ניהול, שאלות, גמר מוזיקלי).';
    if (e.code === 'KeyW') return 'עוד אין משפחה שסיימה את המשחק.';
    if (e.code === 'Digit4' || e.code === 'Numpad4') return 'אין שאלות פעילות בחידון.';
    if (e.code === 'Digit5' || e.code === 'Numpad5') return 'הסטטיסטיקות יוצגו אחרי סיום המשחק בניהול.';
    return 'הפעולה נכשלה.';
  }
}

const SCENE_BY_DIGIT = ['opening', 'welcome', 'leaderboard', 'greetings', 'quiz', 'stats', 'goal', 'wall', 'auction', 'raffle'] as const;
