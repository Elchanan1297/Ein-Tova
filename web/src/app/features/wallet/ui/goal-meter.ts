import { ChangeDetectionStrategy, Component, computed, effect, inject, signal, untracked } from '@angular/core';
import { PointsApi } from '../../../core/points/points-api';
import { Goal } from '../../../core/points/points-models';
import { PointsLive } from '../../../core/points/points-live';
import { CountUp } from '../../../shared/ui/count-up/count-up';

/** מד היעד המשפחתי: כמה נקודות צברנו יחד מתוך היעד, ואבני הדרך (ההפתעה נחשפת כשמגיעים) */
@Component({
  selector: 'app-goal-meter',
  imports: [CountUp],
  template: `
    @if (goal(); as g) {
      <section class="goal lg" aria-labelledby="goal-title">
        <h2 id="goal-title">היעד המשפחתי</h2>
        <p class="nums"><b><app-count-up [value]="g.progress" /></b> <span>מתוך {{ g.target.toLocaleString('he-IL') }}</span></p>
        <div class="bar" role="progressbar" [attr.aria-valuenow]="g.progress" aria-valuemin="0" [attr.aria-valuemax]="g.target"
          [attr.aria-label]="'היעד המשפחתי: ' + pct() + ' אחוז'">
          <span class="fill" [style.width.%]="pct()"></span>
          @for (m of g.milestones; track m.milestoneId) {
            <span class="mark" [class.on]="m.reachedAt" [style.inset-inline-start.%]="(100 * m.threshold) / g.target"></span>
          }
        </div>
        @if (next(); as n) {
          <p class="next">עוד {{ (n.threshold - g.progress).toLocaleString('he-IL') }} נקודות עד: <strong>{{ n.title }}</strong></p>
        }
        @for (m of reached(); track m.milestoneId) {
          <p class="won">✓ {{ m.title }}@if (m.message) { : {{ m.message }} }</p>
        }
      </section>
    }
  `,
  styles: `
    .goal { display: grid; gap: 8px; padding: 16px; border-radius: var(--radius-card); &::after { content: none; } }
    h2 { margin: 0; font: 700 22px var(--font-display); color: var(--color-gold); }
    .nums { display: flex; align-items: baseline; flex-wrap: wrap; gap: 4px 10px; margin: 0; b { font: 700 30px var(--font-display); color: var(--color-gold); } span { color: rgba(248, 243, 234, 0.75); } }
    .bar { position: relative; height: 14px; border-radius: 7px; background: rgba(255, 255, 255, 0.1); overflow: hidden; }
    .fill {
      position: absolute; inset-block: 0; inset-inline-start: 0; border-radius: 7px;
      background: linear-gradient(90deg, #9a7634, #d9b66f, #f2d698);
      transition: width 1.2s cubic-bezier(.2, .8, .2, 1);
    }
    .mark { position: absolute; inset-block: 2px; width: 2px; background: rgba(248, 243, 234, 0.45); &.on { background: var(--color-midnight); } }
    .next { margin: 0; font-size: 15px; color: rgba(248, 243, 234, 0.85); }
    .won { margin: 0; font-size: 14px; color: var(--color-gold); }
    @media (prefers-reduced-motion: reduce) { .fill { transition: none; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class GoalMeter {
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);

  protected readonly goal = signal<Goal | null>(null);
  protected readonly pct = computed(() => {
    const g = this.goal();
    return g && g.target > 0 ? Math.min(100, Math.round((100 * g.progress) / g.target)) : 0;
  });
  protected readonly next = computed(() => this.goal()?.milestones.find((m) => !m.reachedAt) ?? null);
  protected readonly reached = computed(() => (this.goal()?.milestones ?? []).filter((m) => m.reachedAt));

  constructor() {
    effect(() => {
      this.live.goal();
      untracked(() => void this.api.goal().then((g) => this.goal.set(g)).catch(() => undefined));
    });
  }
}
