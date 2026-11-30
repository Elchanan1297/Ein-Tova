import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, input, signal, untracked } from '@angular/core';
import { ShowStage } from '../data/show-points';

const SPIN_MS = 4500;

/**
 * ההגרלה במסך הגדול. לפני: שם ההגרלה וכמה כרטיסים. בהגרלה חדשה: שמות המשתתפים מתחלפים מהר
 * (4.5 שניות, מאט לאט) ואז נחשפים הזוכים. התוצאה עצמה נקבעה בשרת לפני האנימציה.
 */
@Component({
  selector: 'app-raffle-scene',
  template: `
    @if (raffle(); as r) {
      <p class="kicker">הגרלה</p>
      <h1>{{ r.info.title }}</h1>
      @if (spinning()) {
        <p class="spin" aria-live="off">{{ current() }}</p>
      } @else if (r.winners.length) {
        <ul class="winners">
          @for (w of r.winners; track w.position) {
            <li class="rise" [style.--d.s]="0.2 * $index"><strong>{{ w.fullName }}</strong> <span>{{ w.familyName }}</span></li>
          }
        </ul>
        <p class="sub">מזל טוב!</p>
      } @else {
        <p class="sub">{{ r.info.totalTickets }} כרטיסים · {{ r.players.length }} משתתפים</p>
        <p class="sub small">קונים כרטיסים בטלפון, בחנות</p>
      }
    } @else {
      <p class="sub">אין הגרלה פתוחה כרגע</p>
    }
  `,
  styles: `
    :host { display: grid; place-content: center; justify-items: center; gap: 3vh; height: 100%; text-align: center; padding: 0 6vw; }
    .kicker { margin: 0; font-size: 3vh; letter-spacing: 0.14em; color: var(--color-gold); }
    h1 { margin: 0; font: 700 8vh / 1.1 var(--font-display); color: var(--color-cream); }
    .spin { margin: 0; font: 900 12vh / 1 var(--font-display); color: var(--color-gold); min-height: 14vh; }
    .winners { display: grid; gap: 2vh; margin: 0; padding: 0; list-style: none;
      strong { font: 900 10vh / 1.1 var(--font-display); color: var(--color-gold); } span { font-size: 3.4vh; color: rgba(248, 243, 234, 0.8); } }
    .sub { margin: 0; font-size: 4vh; color: rgba(248, 243, 234, 0.85); &.small { font-size: 2.8vh; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RaffleScene {
  readonly data = input<ShowStage | null>(null);
  /** עולה בכל הגרלה חדשה (מהשרת), ומפעיל את האנימציה */
  readonly drawCue = input(0);

  protected readonly raffle = computed(() => this.data()?.raffle ?? null);
  protected readonly spinning = signal(false);
  protected readonly current = signal('');
  private timer: ReturnType<typeof setTimeout> | undefined;
  private lastCue = -1;

  constructor() {
    const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
    effect(() => {
      const cue = this.drawCue();
      untracked(() => {
        if (this.lastCue === -1) {
          this.lastCue = cue; // נכנסים לסצנה: לא מריצים הגרלה ישנה
          return;
        }
        if (cue === this.lastCue || reduced) return;
        this.lastCue = cue;
        this.spin();
      });
    });
    inject(DestroyRef).onDestroy(() => clearTimeout(this.timer));
  }

  private spin(): void {
    const names = this.raffle()?.players ?? [];
    if (!names.length) return;
    this.spinning.set(true);
    const start = performance.now();
    const tick = () => {
      const t = performance.now() - start;
      if (t >= SPIN_MS) {
        this.spinning.set(false);
        return;
      }
      this.current.set(names[Math.floor(Math.random() * names.length)]);
      // מאט לקראת הסוף
      this.timer = setTimeout(tick, 60 + (t / SPIN_MS) ** 2 * 400);
    };
    tick();
  }
}
