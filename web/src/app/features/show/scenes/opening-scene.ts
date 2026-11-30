import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, input, signal } from '@angular/core';
import { ShowOpening } from '../data/show-api';
import { mediaSrc } from '../../../shared/util/media-src';

/** כמה זמן העין לבד במרכז לפני שאבא והשורות נכנסים */
const INTRO_SEC = 5;
/** בלי קריינות (או לפני שידוע האורך): כמה זמן כל שורה */
const LINE_SEC = 5;
/** הכותרת נכנסת כמה שניות לפני סוף הקריינות */
const TITLE_BEFORE_END_SEC = 4;

/**
 * פתיחת האירוע במסך הגדול: העין נפתחת, אחר כך 70 ואבא, השורות אחת אחרי השנייה לאורך הקריינות,
 * ובסוף הכותרת. הכל לפי הזמן של הקריינות, כך שעצירה מהשלט עוצרת גם את התמונה.
 */
@Component({
  selector: 'app-opening-scene',
  template: `
    <div class="intro" [class.on]="t() >= 0.6" [class.out]="t() >= intro" aria-hidden="true">
      <div class="glow"></div>
      <img class="eye sheen" src="assets/logo/ein-tova-eye-dark.svg" alt="" />
    </div>

    <div class="main" [class.on]="t() >= intro">
      <div class="art">
        <span class="seventy" aria-hidden="true">70</span>
        <img src="assets/father-bust.png" alt="אבא" />
      </div>
      <div class="text">
        <img class="logo" src="assets/logo/ein-tova-eye-dark.svg" alt="עין טובה" />
        <div class="lines">
          @for (line of lines(); track $index; let i = $index) {
            <p class="line" [class.on]="i === lineIndex()" [class.past]="i < lineIndex() || titleOn()">{{ line }}</p>
          }
          <h1 class="title" [class.on]="titleOn()">{{ opening()?.title }}</h1>
        </div>
      </div>
    </div>
  `,
  styles: `
    :host { position: absolute; inset: 0; display: block; }
    :host(.paused) * { animation-play-state: paused !important; }

    .intro { position: absolute; inset: 0; display: grid; place-items: center; opacity: 0; transition: opacity 1.6s ease; }
    .intro.on { opacity: 1; }
    .intro.out { opacity: 0; transition-duration: 1.2s; }
    .glow {
      position: absolute; width: 90vh; height: 90vh; border-radius: 50%;
      background: radial-gradient(circle, rgba(217, 182, 111, 0.35), transparent 65%);
      animation: breathe 5s ease-in-out infinite;
    }
    .eye { position: relative; width: min(60vw, 70vh); transform: scale(0.9); transition: transform 5s cubic-bezier(0.2, 0.7, 0.2, 1); }
    .intro.on .eye { transform: scale(1); }
    @keyframes breathe { 50% { transform: scale(1.08); opacity: 0.8; } }

    .main {
      position: absolute; inset: 0; display: grid; grid-template-columns: 1fr 1fr; align-items: center; gap: 4vw; padding: 0 6vw;
      opacity: 0; transition: opacity 1.4s ease 0.4s;
    }
    .main.on { opacity: 1; }
    .art { position: relative; display: grid; place-items: end center; height: 82vh; transform: translateY(6vh); transition: transform 2.4s cubic-bezier(0.34, 1.3, 0.5, 1) 0.4s; }
    .main.on .art { transform: none; }
    .seventy {
      position: absolute; top: 2vh; inset-inline: 0; text-align: center;
      font: 900 52vh / 0.9 var(--font-display); letter-spacing: -0.04em;
      background: linear-gradient(180deg, #f2d698, var(--color-gold) 45%, var(--color-gold-deep));
      -webkit-background-clip: text; background-clip: text; color: transparent;
    }
    .art img {
      position: relative; height: 70vh;
      -webkit-mask-image: linear-gradient(180deg, #000 70%, transparent);
      mask-image: linear-gradient(180deg, #000 70%, transparent);
    }

    .text { display: grid; justify-items: center; align-content: center; gap: 6vh; height: 100%; text-align: center; }
    .logo { width: min(26vw, 36vh); }
    /* כל השורות באותו תא: אחת נכנסת, הקודמת עולה ונעלמת */
    .lines { display: grid; place-items: center; min-height: 34vh; width: 100%; }
    .line, .title { grid-area: 1 / 1; margin: 0; opacity: 0; transform: translateY(3vh); transition: opacity 1.1s ease, transform 1.4s cubic-bezier(0.2, 0.7, 0.2, 1); }
    .line { font-size: 5.4vh; font-weight: 600; line-height: 1.4; color: var(--color-cream); }
    .line.on, .title.on { opacity: 1; transform: none; }
    .line.past { opacity: 0; transform: translateY(-3vh); }
    .title {
      font: 900 11vh / 1.1 var(--font-display);
      text-wrap: balance;
      background: linear-gradient(180deg, #f2d698, var(--color-gold) 50%, var(--color-gold-deep));
      -webkit-background-clip: text; background-clip: text; color: transparent;
    }

    @media (prefers-reduced-motion: reduce) {
      .glow { animation: none; }
      .eye, .art, .line, .title { transition-property: opacity; transform: none; }
    }
  `,
  host: { '[class.paused]': 'paused()' },
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class OpeningScene {
  readonly opening = input.required<ShowOpening | null>();
  /** "התחלת המצגת" נלחץ (לפני זה הדפדפן לא ייתן לנגן) */
  readonly active = input.required<boolean>();
  readonly paused = input.required<boolean>();

  protected readonly intro = INTRO_SEC;
  /** הזמן מתחילת הפתיחה, בשניות. עם קריינות: המיקום בקובץ */
  protected readonly t = signal(0);
  private readonly duration = signal<number | null>(null);

  protected readonly lines = computed(() =>
    (this.opening()?.lines ?? '').split('\n').map((l) => l.trim()).filter(Boolean),
  );
  /** סוף השורות = כניסת הכותרת. עם קריינות: כמה שניות לפני הסוף */
  private readonly linesEnd = computed(() => {
    const n = this.lines().length;
    const byLines = INTRO_SEC + 1 + n * LINE_SEC;
    const d = this.duration();
    return d && d - TITLE_BEFORE_END_SEC > INTRO_SEC + 1 + n * 2 ? d - TITLE_BEFORE_END_SEC : byLines;
  });
  protected readonly lineIndex = computed(() => {
    const n = this.lines().length;
    const start = INTRO_SEC + 1;
    const t = this.t();
    if (!n || t < start || t >= this.linesEnd()) return -1;
    return Math.min(n - 1, Math.floor((t - start) / ((this.linesEnd() - start) / n)));
  });
  protected readonly titleOn = computed(() => this.t() >= this.linesEnd());

  private audio: HTMLAudioElement | null = null;
  private frame = 0;
  private last = 0;

  constructor() {
    effect(() => {
      const url = this.opening()?.audioUrl ?? null;
      if (url && !this.audio) {
        const a = new Audio(mediaSrc(url));
        a.preload = 'auto';
        a.addEventListener('loadedmetadata', () => this.duration.set(Number.isFinite(a.duration) ? a.duration : null));
        this.audio = a;
      }
    });
    // מנגנים רק אחרי הלחיצה, ועוצרים כשהשלט עוצר
    effect(() => {
      const run = this.active() && !this.paused() && this.opening() !== null;
      if (run) this.audio?.play().catch(() => undefined);
      else this.audio?.pause();
    });

    const tick = (now: number) => {
      const dt = this.last ? (now - this.last) / 1000 : 0;
      this.last = now;
      if (this.active() && !this.paused() && this.opening() !== null) {
        const a = this.audio;
        // עם קריינות: הזמן של הקובץ (גם אם נטען לאט). בלי: שעון
        if (a && !a.ended && !a.error) this.t.set(Math.round(a.currentTime * 10) / 10);
        else if (!a || a.error) this.t.update((x) => x + dt);
      }
      this.frame = requestAnimationFrame(tick);
    };
    this.frame = requestAnimationFrame(tick);

    inject(DestroyRef).onDestroy(() => {
      cancelAnimationFrame(this.frame);
      this.audio?.pause();
      this.audio = null;
    });
  }
}
