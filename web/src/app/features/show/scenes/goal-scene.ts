import { ChangeDetectionStrategy, Component, computed, input } from '@angular/core';
import { CountUp } from '../../../shared/ui/count-up/count-up';
import { ShowPoints } from '../data/show-points';

/** היעד המשפחתי במסך הגדול: מספר גדול, פס התקדמות זהוב ואבני הדרך */
@Component({
  selector: 'app-goal-scene',
  imports: [CountUp],
  template: `
    @if (goal(); as g) {
      <p class="kicker rise">היעד המשפחתי</p>
      <p class="num rise" style="--d: 0.1s"><app-count-up [value]="g.progress" /></p>
      <p class="of rise" style="--d: 0.15s">נקודות טובות מתוך {{ g.target.toLocaleString('he-IL') }}</p>
      <div class="bar rise" style="--d: 0.2s">
        <span class="fill" [style.width.%]="pct()"></span>
        @for (m of g.milestones; track m.milestoneId) {
          <span class="mark" [class.on]="m.reachedAt" [style.inset-inline-start.%]="(100 * m.threshold) / g.target">
            <span class="lbl">{{ m.title }}</span>
          </span>
        }
      </div>
    } @else {
      <span class="eye-loader" style="--eye-size: 160px" role="status" aria-label="טוען"></span>
    }
  `,
  styles: `
    :host { display: grid; place-content: center; justify-items: center; gap: 2vh; height: 100%; padding: 0 8vw; text-align: center; }
    .kicker { margin: 0; font-size: 3vh; font-weight: 600; letter-spacing: 0.14em; color: var(--color-gold); }
    .num { margin: 0; font: 900 22vh / 1 var(--font-display); color: var(--color-gold); }
    .of { margin: 0; font-size: 3.4vh; color: rgba(248, 243, 234, 0.85); }
    .bar { position: relative; width: 76vw; height: 4vh; margin-top: 6vh; border-radius: 2vh; background: rgba(255, 255, 255, 0.1); }
    .fill { position: absolute; inset-block: 0; inset-inline-start: 0; border-radius: 2vh; background: linear-gradient(90deg, #9a7634, #d9b66f, #f2d698);
      transition: width 1.6s cubic-bezier(.2, .8, .2, 1); }
    .mark { position: absolute; top: -1vh; bottom: -1vh; width: 3px; background: rgba(248, 243, 234, 0.5); &.on { background: #fff; } }
    .lbl { position: absolute; top: 6vh; transform: translateX(50%); white-space: nowrap; font-size: 2.2vh; color: rgba(248, 243, 234, 0.75); }
    .mark.on .lbl { color: var(--color-gold); font-weight: 700; }
    @media (prefers-reduced-motion: reduce) { .fill { transition: none; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class GoalScene {
  readonly data = input<ShowPoints | null>(null);
  protected readonly goal = computed(() => this.data()?.goal ?? null);
  protected readonly pct = computed(() => {
    const g = this.goal();
    return g && g.target > 0 ? Math.min(100, (100 * g.progress) / g.target) : 0;
  });
}
