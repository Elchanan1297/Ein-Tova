import { ChangeDetectionStrategy, Component, effect, inject, signal, untracked } from '@angular/core';
import { PointsLive } from '../../core/points/points-live';
import { Coin } from '../../shared/ui/coin/coin';

/** הגענו לאבן דרך: הודעה אחת חגיגית לכמה שניות (בלי קונפטי מתמשך) */
@Component({
  selector: 'app-milestone-toast',
  imports: [Coin],
  template: `
    @if (shown(); as m) {
      <div class="toast lg" role="status" (click)="shown.set(null)">
        <app-coin [shine]="true" />
        <div>
          <strong>הגענו יחד ל־{{ m.threshold.toLocaleString('he-IL') }} נקודות!</strong>
          <p>{{ m.message || m.title }}</p>
        </div>
      </div>
    }
  `,
  styles: `
    :host { position: fixed; z-index: 30; inset-inline: 12px; top: calc(64px + env(safe-area-inset-top)); display: flex; justify-content: center; pointer-events: none; }
    .toast {
      display: flex; align-items: center; gap: 12px; width: min(100%, 520px); padding: 14px 16px; border-radius: 22px;
      background-color: rgba(30, 34, 53, 0.94); pointer-events: auto; animation: rise .6s cubic-bezier(.34,1.5,.5,1) both;
      &::after { content: none; }
      app-coin { width: 46px; height: 46px; }
      strong { color: var(--color-gold); font-size: 17px; }
      p { margin: 2px 0 0; }
    }
    @media (prefers-reduced-motion: reduce) { .toast { animation: none; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MilestoneToast {
  private readonly live = inject(PointsLive);
  protected readonly shown = signal<{ title: string; threshold: number; message: string | null } | null>(null);
  private timer: ReturnType<typeof setTimeout> | undefined;

  constructor() {
    effect(() => {
      const m = this.live.milestone();
      if (!m) return;
      untracked(() => {
        this.shown.set(m);
        this.live.milestone.set(null);
        clearTimeout(this.timer);
        this.timer = setTimeout(() => this.shown.set(null), 8000);
      });
    });
  }
}
