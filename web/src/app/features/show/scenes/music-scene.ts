import {
  ChangeDetectionStrategy,
  Component,
  DestroyRef,
  ElementRef,
  afterNextRender,
  computed,
  effect,
  inject,
  input,
  signal,
  untracked,
  viewChild,
} from '@angular/core';
import { TimerRing } from '../../game/ui/timer-ring';
import { MusicQuestion, ShowMusic, utcMs } from '../data/show-api';
import { MusicMedia } from '../data/music-media';
import { MusicAudio, MusicCue } from './music-audio';

const LETTERS = ['א', 'ב', 'ג', 'ד', 'ה', 'ו'];
/** הספירה במסך המעבר */
const INTRO_COUNTDOWN = 10;
const BARS = 56;

/**
 * הגמר המוזיקלי במסך הגדול. המצב (שלב, זמנים, תשובות) מגיע מהשרת; השמע מתנגן רק כאן.
 * Intro: מסך מעבר עם ספירה · Asking: "מזהים את המנגינה?", גלי קול לפי השמע, והתשובות מרגע הפתיחה ·
 * Revealed: התשובה הנכונה, ההסבר, כמה צדקו, והמשך השיר (בשאלת הסיום: קטע ארוך לשירה משותפת).
 */
@Component({
  selector: 'app-music-scene',
  imports: [TimerRing],
  templateUrl: './music-scene.html',
  styleUrl: './music-scene.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MusicScene {
  private readonly media = inject(MusicMedia);
  private readonly canvas = viewChild<ElementRef<HTMLCanvasElement>>('waves');

  readonly music = input.required<ShowMusic | null>();
  readonly questions = input.required<MusicQuestion[]>();
  /** "התחלת המצגת" נלחץ (לפני זה הדפדפן לא ייתן לנגן) */
  readonly active = input.required<boolean>();
  readonly paused = input(false);
  /** עולה בכל "מההתחלה" */
  readonly cue = input(0);
  /** הפרש שעון השרת מהמחשב */
  readonly clockOffset = input(0);

  protected readonly letters = LETTERS;
  protected readonly notes = ['♪', '♫', '♩', '♬', '♪', '♫', '♩', '♬'];
  private readonly now = signal(Date.now());
  /** השמע לא התנגן (קובץ תקול): הודעה קטנה בפינה, והמשחק ממשיך */
  protected readonly audioFailed = signal(false);
  protected readonly audioPlaying = signal(false);
  private readonly audio = new MusicAudio();

  protected readonly m = computed(() => this.music());
  protected readonly phase = computed(() => this.m()?.phase ?? 'Idle');
  /** השאלה הנוכחית עם נתוני השמע (מהרשימה של המנהל) */
  protected readonly question = computed(() => {
    const id = this.m()?.questionId;
    return id == null ? null : (this.questions().find((q) => q.questionId === id) ?? null);
  });
  private readonly serverNow = computed(() => this.now() + this.clockOffset());

  protected readonly introLeft = computed(() => {
    const at = utcMs(this.m()?.phaseAt);
    return isNaN(at) ? 0 : Math.max(0, INTRO_COUNTDOWN - Math.floor((this.serverNow() - at) / 1000));
  });
  /** שניות עד שהתשובות נפתחות (null = כבר פתוחות או מושהה) */
  protected readonly opensIn = computed(() => {
    const m = this.m();
    if (!m || m.phase !== 'Asking' || m.holdMs != null) return null;
    const left = Math.ceil((utcMs(m.opensAt) - this.serverNow()) / 1000);
    return left > 0 ? left : null;
  });
  protected readonly secondsLeft = computed(() => {
    const m = this.m();
    if (!m?.closesAt) return 0;
    return Math.max(0, Math.ceil((utcMs(m.closesAt) - this.serverNow()) / 1000));
  });
  /** התשובות במסך: מהשרת כשנפתחו; אחרי החשיפה עם סימון */
  protected readonly options = computed(() => this.m()?.options ?? []);
  protected readonly correct = computed(() => this.options().find((o) => o.optionId === this.m()?.correctOptionId) ?? null);
  protected readonly pct = computed(() => {
    const s = this.m()?.stats;
    return s?.answered ? Math.round((100 * s.correct) / s.answered) : null;
  });
  /** כמה קבצים מוכנים בזיכרון (במסך המעבר, למפעיל) */
  protected readonly readyText = computed(() => {
    const all = [...new Set(this.questions().flatMap((q) => [q.audioUrl, q.revealLenSec ? q.revealAudioUrl : '']).filter(Boolean))];
    if (!all.length) return null;
    const st = this.media.status();
    const ready = all.filter((u) => st.get(u) === 'ready').length;
    const failed = all.filter((u) => st.get(u) === 'failed').length;
    return failed ? `${ready}/${all.length} שירים מוכנים · ${failed} לא נטענו` : `${ready}/${all.length} שירים מוכנים`;
  });

  /** מה צריך להתנגן עכשיו */
  private readonly target = computed<MusicCue | null>(() => {
    const m = this.m(), q = this.question();
    if (!m || !q || !this.active()) return null;
    const cue = this.cue();
    if (m.phase === 'Asking')
      return { key: `q${q.questionId}:${cue}`, src: this.media.src(q.audioUrl), start: q.clipStartSec, len: q.clipLenSec };
    if (m.phase === 'Revealed' && q.revealLenSec)
      return { key: `r${q.questionId}:${cue}`, src: this.media.src(q.revealAudioUrl), start: q.revealStartSec, len: q.revealLenSec };
    return null;
  });

  constructor() {
    const clock = setInterval(() => this.now.set(Date.now()), 250);
    this.audio.onError = () => this.audioFailed.set(true);
    this.audio.el.addEventListener('playing', () => { this.audioFailed.set(false); this.audioPlaying.set(true); });
    this.audio.el.addEventListener('pause', () => this.audioPlaying.set(false));

    effect(() => {
      const t = this.target();
      untracked(() => {
        if (t?.key) this.audioFailed.set(false);
        void this.audio.play(t);
      });
    });
    effect(() => this.audio.setPaused(this.paused()));

    // טעינה מוקדמת של כל השירים ברגע שהרשימה מגיעה
    effect(() => {
      const urls = this.questions().flatMap((q) => (q.revealLenSec ? [q.audioUrl, q.revealAudioUrl] : [q.audioUrl]));
      untracked(() => void this.media.preload(urls));
    });

    afterNextRender(() => this.draw());
    inject(DestroyRef).onDestroy(() => {
      clearInterval(clock);
      cancelAnimationFrame(this.raf);
      this.audio.dispose();
    });
  }

  protected optionClass(id: number): string {
    const m = this.m();
    if (m?.phase !== 'Revealed') return '';
    return id === m.correctOptionId ? 'correct' : 'wrong';
  }

  protected picked(id: number): number | null {
    const s = this.m()?.stats;
    if (!s?.answered) return null;
    const p = s.picks.find((x) => x.optionId === id)?.picked ?? 0;
    return Math.round((100 * p) / s.answered);
  }

  // ---------- גלי קול ----------
  private raf = 0;
  private readonly levels = new Float32Array(BARS);

  /** פסים לפי התדרים של השמע שמתנגן (סימטרי מהמרכז). בלי Analyser: גלים רכים לפי הזמן */
  private draw(): void {
    const loop = () => {
      this.raf = requestAnimationFrame(loop);
      const c = this.canvas()?.nativeElement;
      if (!c) return;
      const w = c.clientWidth, h = c.clientHeight;
      if (!w || !h) return;
      const dpr = Math.min(2, devicePixelRatio || 1);
      if (c.width !== Math.round(w * dpr)) { c.width = Math.round(w * dpr); c.height = Math.round(h * dpr); }
      const g = c.getContext('2d');
      if (!g) return;
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, w, h);

      const an = this.audio.analyser, playing = this.audio.playing;
      const data = an ? new Uint8Array(an.frequencyBinCount) : null;
      if (an && data) an.getByteFrequencyData(data);
      const half = BARS / 2, t = performance.now() / 1000;
      for (let i = 0; i < BARS; i++) {
        const k = Math.abs(i - half + 0.5) / half; // 0 במרכז, 1 בקצוות
        let v: number;
        if (playing && data) v = data[Math.min(data.length - 1, Math.floor(k * data.length * 0.7))] / 255;
        else if (playing) v = 0.35 + 0.3 * Math.sin(t * 3 + i * 0.6) * Math.sin(t * 1.3 + i * 0.2);
        else v = 0.06 + 0.04 * Math.sin(t * 1.5 + i * 0.5);
        this.levels[i] += (Math.max(0.04, v) - this.levels[i]) * 0.25;
      }
      const gap = w / BARS, bw = gap * 0.56;
      const grad = g.createLinearGradient(0, h, 0, 0);
      grad.addColorStop(0, '#9A7634');
      grad.addColorStop(0.5, '#D9B66F');
      grad.addColorStop(1, '#F2D698');
      g.fillStyle = grad;
      for (let i = 0; i < BARS; i++) {
        const bh = Math.max(4, this.levels[i] * h * 0.92);
        const x = i * gap + (gap - bw) / 2, y = (h - bh) / 2;
        g.beginPath();
        g.roundRect(x, y, bw, bh, bw / 2);
        g.fill();
      }
    };
    loop();
  }
}
