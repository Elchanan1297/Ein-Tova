import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, signal, untracked } from '@angular/core';
import { Router, RouterLink } from '@angular/router';
import { ConfigStore } from '../../core/config/config-store';
import { PointsApi } from '../../core/points/points-api';
import { Mission } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { Icon } from '../../shared/ui/icon/icon';

/** משימת בזק פעילה: פס קטן מעל סרגל הטאבים עם ספירה לאחור. מופיע בזמן אמת, בלי רענון */
@Component({
  selector: 'app-flash-banner',
  imports: [RouterLink, Icon],
  template: `
    @if (current(); as m) {
      <a class="flash lg gs press" [routerLink]="['/missions', m.missionId]" role="status">
        <app-icon name="sparkles" />
        <span class="t"><strong>משימת בזק!</strong> {{ m.title }} · {{ m.points }} נקודות</span>
        <span class="clock" dir="ltr">{{ left() }}</span>
      </a>
    }
  `,
  styles: `
    :host { position: fixed; z-index: 19; inset-inline: 12px; bottom: calc(96px + env(safe-area-inset-bottom)); display: flex; justify-content: center; pointer-events: none; }
    .flash {
      display: flex; align-items: center; gap: 10px; width: min(100%, 540px); min-height: 50px; padding: 8px 16px;
      border-radius: var(--radius-pill); text-decoration: none; pointer-events: auto; animation: rise .5s cubic-bezier(.2,.8,.2,1) both;
      app-icon { width: 20px; height: 20px; flex: none; }
    }
    .t { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .clock { font-weight: 700; font-variant-numeric: tabular-nums; }
    @media (prefers-reduced-motion: reduce) { .flash { animation: none; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class FlashBanner {
  private readonly config = inject(ConfigStore);
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);
  private readonly router = inject(Router);

  private readonly flash = signal<Mission[]>([]);
  private readonly now = signal(Date.now());

  /** הבזק הראשון שעוד פתוח (ולא כשכבר נמצאים במסך שלו) */
  protected readonly current = computed(() => {
    const now = this.now();
    return this.flash().find((m) => m.closesAt && Date.parse(m.closesAt + 'Z') > now && !this.router.url.endsWith(`/missions/${m.missionId}`)) ?? null;
  });
  protected readonly left = computed(() => {
    const m = this.current();
    if (!m?.closesAt) return '';
    const s = Math.max(0, Math.round((Date.parse(m.closesAt + 'Z') - this.now()) / 1000));
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  });

  constructor() {
    const timer = setInterval(() => this.now.set(Date.now()), 1000);
    inject(DestroyRef).onDestroy(() => clearInterval(timer));
    effect(() => {
      this.live.missions();
      this.live.notifications();
      const on = this.config.flashEnabled();
      untracked(() => (on ? void this.load() : this.flash.set([])));
    });
  }

  private async load(): Promise<void> {
    try {
      const all = await this.api.missions();
      this.flash.set(all.filter((m) => m.kind === 'Flash' && m.state === 'Available'));
    } catch {
      // בלי בזק עד הטעינה הבאה
    }
  }
}
