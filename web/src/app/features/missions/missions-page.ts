import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, effect, inject, signal, untracked } from '@angular/core';
import { RouterLink } from '@angular/router';
import { ConfigStore } from '../../core/config/config-store';
import { PointsApi } from '../../core/points/points-api';
import { Mission } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { Coin } from '../../shared/ui/coin/coin';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon, IconName } from '../../shared/ui/icon/icon';
import { STATE_UI } from './mission-state';

/** לוח המשימות: כרטיס לכל משימה עם המצב האישי. מתעדכן חי כשמשימה נפתחת או נסגרת */
@Component({
  selector: 'app-missions-page',
  imports: [RouterLink, DatePipe, Coin, EyeLoader, Icon],
  template: `
    <header class="head rise">
      <h1>משימות</h1>
      <p>כל משימה מוסיפה {{ config.currencyName() }}.</p>
      @if (config.pointsPaused()) {
        <p class="paused" role="status">המשימות בהפסקה כרגע. נחזור בקרוב.</p>
      }
    </header>

    @if (missions() === null) {
      @if (failed()) {
        <p class="note" role="alert">לא הצלחנו לטעון את המשימות. נסו שוב בעוד רגע.</p>
      } @else {
        <app-eye-loader [size]="48" label="טוען משימות" />
      }
    } @else if (missions()!.length === 0) {
      <p class="note">עוד אין משימות. ממש בקרוב.</p>
    } @else {
      <ul class="list">
        @for (m of missions(); track m.missionId; let i = $index) {
          <li class="rise" [style.--d.s]="0.05 + i * 0.04">
            <a class="card b lg press" [routerLink]="['/missions', m.missionId]" [attr.data-state]="m.state">
              <span class="badge">
                @if (m.imageUrl) { <img [src]="m.imageUrl" alt="" loading="lazy" /> } @else { <app-icon [name]="icon(m)" /> }
              </span>
              <span class="body">
                <strong>{{ m.title }}</strong>
                <span class="state">
                  <app-icon [name]="ui[m.state].icon" />
                  {{ ui[m.state].label }}
                  @if (m.state === 'Locked' && m.opensAt) { · {{ m.opensAt + 'Z' | date: 'd/M HH:mm' }} }
                  @if (m.state === 'Available' && m.closesAt) { · עד {{ m.closesAt + 'Z' | date: 'd/M HH:mm' }} }
                </span>
              </span>
              <span class="pts"><app-coin /> {{ m.points }}</span>
            </a>
          </li>
        }
      </ul>
    }
  `,
  styles: `
    :host { display: grid; gap: 18px; padding-top: 40px; }
    .head h1 { font-family: var(--font-display); color: var(--color-gold); }
    .head p { margin: 6px 0 0; color: rgba(248, 243, 234, 0.78); }
    .head .paused { color: var(--color-gold); font-weight: 600; }
    .list { display: grid; gap: 12px; margin: 0; padding: 0; list-style: none; }
    .card {
      display: flex;
      align-items: center;
      gap: 12px;
      min-height: 78px;
      padding: 14px;
      border-radius: 22px;
      color: var(--color-cream);
      text-decoration: none;
      &::after { content: none; }
      &[data-state='Done'], &[data-state='Closed'], &[data-state='Full'], &[data-state='Locked'] { opacity: 0.72; }
      &[data-state='Revision'] { border-color: rgba(240, 178, 107, 0.6); }
      &:focus-visible { outline: 2px solid var(--color-gold); outline-offset: 2px; }
    }
    .badge {
      display: grid;
      place-items: center;
      flex: none;
      width: 46px;
      height: 46px;
      border-radius: 50%;
      background: rgba(217, 182, 111, 0.2);
      color: var(--color-gold);
      overflow: hidden;
      app-icon { width: 22px; height: 22px; }
      img { width: 100%; height: 100%; object-fit: cover; }
    }
    .body { display: grid; gap: 4px; flex: 1; min-width: 0; }
    strong { font-size: 17px; overflow-wrap: anywhere; }
    .state { display: flex; align-items: center; gap: 5px; font-size: 14px; color: rgba(248, 243, 234, 0.72); app-icon { width: 15px; height: 15px; } }
    [data-state='Revision'] .state { color: #f0c48f; }
    [data-state='Available'] .state { color: var(--color-gold); }
    .pts { display: flex; align-items: center; gap: 6px; flex: none; font-weight: 700; color: var(--color-gold); app-coin { width: 22px; height: 22px; } }
    .note { color: rgba(248, 243, 234, 0.75); }
    @media (min-width: 744px) { .list { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class MissionsPage {
  protected readonly config = inject(ConfigStore);
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);

  protected readonly missions = signal<Mission[] | null>(null);
  protected readonly failed = signal(false);
  protected readonly ui = STATE_UI;

  constructor() {
    effect(() => {
      this.live.missions();
      this.live.wallet();
      untracked(() => void this.load());
    });
  }

  protected icon(m: Mission): IconName {
    return (m.icon as IconName) || DEFAULT_ICON[m.inputType] || 'sparkles';
  }

  private async load(): Promise<void> {
    try {
      this.missions.set(await this.api.missions());
      this.failed.set(false);
    } catch {
      this.failed.set(this.missions() === null);
    }
  }
}

export const DEFAULT_ICON: Partial<Record<Mission['inputType'], IconName>> = {
  ShortText: 'pencil',
  LongText: 'pencil',
  Image: 'image',
  Audio: 'mic',
  SongLink: 'play',
  Choice: 'check',
  SimpleConfirm: 'check-circle',
  AutoDetected: 'gift',
};
