import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { HttpErrorResponse } from '@angular/common/http';
import { RouterLink } from '@angular/router';
import { EyeLoader } from '../../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../../shared/ui/icon/icon';
import { AdminFamily, AdminGuest, GuestsApi } from '../data/guests-api';
import { ADMIN_ERRORS, AdminMission, PointsAdminApi } from '../data/points-admin-api';
import { MissionEditor } from './ui/mission-editor';

const INPUT_LABEL: Record<string, string> = {
  LongText: 'טקסט ארוך', ShortText: 'טקסט קצר', Image: 'תמונה', Audio: 'הקלטה', SongLink: 'קישור לשיר',
  Choice: 'בחירה', SimpleConfirm: 'אישור פשוט', AutoDetected: 'אוטומטית',
};

/** משימות: יצירה, עריכה, שכפול, הפעלה והשהיה, מחיקה (רק אם אין הגשות) */
@Component({
  selector: 'app-missions-admin',
  imports: [DatePipe, RouterLink, EyeLoader, Icon, MissionEditor],
  template: `
    <header class="head">
      <div>
        <h1>משימות</h1>
        <p>המשתתפים רואים רק משימות פעילות. כל השינויים מופיעים אצלם מיד.</p>
      </div>
      <div class="actions">
        <a class="b lg press btn" routerLink="/admin/points"><app-icon name="sliders" /> הדלקה והגדרות</a>
        <button type="button" class="b lg gs press btn" (click)="edit(null)"><app-icon name="plus" /> משימה חדשה</button>
      </div>
    </header>

    @if (missions() === null) {
      <app-eye-loader [size]="44" label="טוען משימות" />
    } @else if (missions()!.length === 0) {
      <p class="muted">עוד אין משימות. התחילו מ"משימה חדשה".</p>
    } @else {
      <ul class="list">
        @for (m of missions(); track m.missionId) {
          <li class="card lg" [class.off]="!m.isActive">
            <span class="ico"><app-icon [name]="$any(m.icon) || 'sparkles'" /></span>
            <div class="main">
              <strong>{{ m.title }}</strong>
              <div class="meta">
                <span class="chip gold">{{ pts(m) }} נק׳</span>
                <span class="chip">{{ inputLabel[m.inputType] }}</span>
                @if (m.kind === 'Auto') { <span class="chip">{{ m.autoEvent === 'GameStarted' ? 'התחיל לשחק' : m.autoEvent === 'CorrectAnswer' ? 'ענה נכון' : 'סיים את המשחק' }}</span> }
                @if (m.kind === 'Flash') { <span class="chip gold"><app-icon name="sparkles" /> בזק</span> }
                @if (m.requiresApproval) { <span class="chip">דורש אישור</span> }
                @if (m.isSecret) { <span class="chip"><app-icon name="lock" /> סודית</span> }
                @if (m.assignmentsJson) { <span class="chip"><app-icon name="users" /> קהל נבחר</span> }
                @if (m.opensAt) { <span class="chip">מ־{{ m.opensAt + 'Z' | date: 'd/M HH:mm' }}</span> }
                @if (m.closesAt) { <span class="chip">עד {{ m.closesAt + 'Z' | date: 'd/M HH:mm' }}</span> }
                <span class="chip" [class.ok]="m.isActive" [class.off]="!m.isActive">{{ m.isActive ? 'פעילה' : 'מושהית' }}</span>
              </div>
              <small class="muted">
                @if (m.kind === 'Auto') { הוענקה ל־{{ m.autoGranted }} } @else { {{ m.approved }} אושרו · {{ m.pending }} בבדיקה }
              </small>
            </div>
            <div class="tools">
              @if (m.kind === 'Flash') {
                @if (flashFor() === m.missionId) {
                  <input class="mins" type="number" min="1" max="240" aria-label="דקות" [value]="flashMinutes()" (input)="flashMinutes.set(+$any($event.target).value)" />
                  <button type="button" class="b lg gs press btn" (click)="launch(m)">הפעלה ל־{{ flashMinutes() }} דק׳</button>
                  <button type="button" class="b btn" (click)="flashFor.set(null)">ביטול</button>
                } @else {
                  <button type="button" class="b lg gs press btn" (click)="flashFor.set(m.missionId)"><app-icon name="sparkles" /> הפעלת בזק</button>
                }
              }
              <button type="button" class="b btn" (click)="toggle(m)">{{ m.isActive ? 'השהיה' : 'הפעלה' }}</button>
              <button type="button" class="b btn" (click)="edit(m)" aria-label="עריכה"><app-icon name="pencil" /></button>
              <button type="button" class="b btn" (click)="duplicate(m)" aria-label="שכפול"><app-icon name="copy" /></button>
              <button type="button" class="b btn danger" (click)="remove(m)" [attr.aria-label]="confirmDelete() === m.missionId ? 'בטוח? למחוק' : 'מחיקה'">
                @if (confirmDelete() === m.missionId) { בטוח? } @else { <app-icon name="trash" /> }
              </button>
            </div>
          </li>
        }
      </ul>
    }

    @if (editing(); as e) {
      <app-mission-editor
        [mission]="e.mission"
        [families]="families()"
        [guests]="guests()"
        (saved)="load(); flash('נשמר')"
        (closed)="editing.set(null)"
      />
    }
    @if (toast(); as t) {
      <p class="toast lg" [class.error]="t.error" role="status">{{ t.text }}</p>
    }
  `,
  styleUrls: ['../points/ui/points-admin-common.scss'],
  styles: `
    .list { display: grid; gap: 10px; margin: 0; padding: 0; list-style: none; }
    @media (min-width: 1280px) { .list { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
    li.card { display: flex; flex-wrap: wrap; align-items: center; gap: 12px; &.off { opacity: 0.7; } }
    .ico { display: grid; place-items: center; width: 42px; height: 42px; flex: none; border-radius: 50%; background: rgba(217, 182, 111, 0.18); color: var(--color-gold); app-icon { width: 20px; height: 20px; } }
    .main { display: grid; gap: 6px; flex: 1; min-width: 220px; strong { font-size: 17px; } }
    .meta { display: flex; flex-wrap: wrap; gap: 6px; }
    .tools { display: flex; flex-wrap: wrap; gap: 4px; }
    .tools .btn { min-height: 38px; padding: 6px 12px; background: rgba(255, 255, 255, 0.06); }
    .tools .btn.gs { background-color: transparent; }
    .mins { width: 80px; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class MissionsAdmin {
  private readonly api = inject(PointsAdminApi);
  private readonly guestsApi = inject(GuestsApi);

  protected readonly missions = signal<AdminMission[] | null>(null);
  protected readonly families = signal<AdminFamily[]>([]);
  protected readonly guests = signal<AdminGuest[]>([]);
  protected readonly editing = signal<{ mission: AdminMission | null } | null>(null);
  protected readonly confirmDelete = signal<number | null>(null);
  protected readonly toast = signal<{ text: string; error: boolean } | null>(null);
  protected readonly flashFor = signal<number | null>(null);
  protected readonly flashMinutes = signal(10);
  protected readonly inputLabel = INPUT_LABEL;
  private toastTimer: ReturnType<typeof setTimeout> | undefined;

  constructor() {
    void this.load();
    void this.guestsApi.list().then((r) => {
      this.families.set(r.families);
      this.guests.set(r.guests);
    }).catch(() => undefined);
  }

  protected pts(m: AdminMission): number {
    return Math.round(m.points * m.multiplier);
  }

  async load(): Promise<void> {
    try {
      this.missions.set(await this.api.missions());
    } catch {
      this.flash('לא הצלחנו לטעון את המשימות', true);
      this.missions.update((m) => m ?? []);
    }
  }

  protected edit(m: AdminMission | null): void {
    this.editing.set({ mission: m });
  }

  protected async toggle(m: AdminMission): Promise<void> {
    await this.run(() => this.api.setMissionActive(m.missionId, !m.isActive), m.isActive ? 'הושהתה' : 'הופעלה');
  }

  /** משימת בזק: נפתחת עכשיו לכמה דקות, וכולם מקבלים התראה */
  protected async launch(m: AdminMission): Promise<void> {
    const minutes = Math.round(Number(this.flashMinutes()));
    if (!(minutes >= 1 && minutes <= 240)) return this.flash('דקות: בין 1 ל־240', true);
    this.flashFor.set(null);
    await this.run(() => this.api.launchFlash(m.missionId, minutes), `הבזק פתוחה ל־${minutes} דקות`);
  }

  protected async duplicate(m: AdminMission): Promise<void> {
    await this.run(() => this.api.duplicateMission(m.missionId), 'שוכפלה (מושהית)');
  }

  protected async remove(m: AdminMission): Promise<void> {
    if (this.confirmDelete() !== m.missionId) {
      this.confirmDelete.set(m.missionId);
      setTimeout(() => this.confirmDelete.set(null), 4000);
      return;
    }
    this.confirmDelete.set(null);
    await this.run(() => this.api.deleteMission(m.missionId), 'נמחקה');
  }

  flash(text: string, error = false): void {
    clearTimeout(this.toastTimer);
    this.toast.set({ text, error });
    this.toastTimer = setTimeout(() => this.toast.set(null), 3000);
  }

  private async run(action: () => Promise<unknown>, ok: string): Promise<void> {
    try {
      await action();
      this.flash(ok);
      await this.load();
    } catch (e) {
      const s = e instanceof HttpErrorResponse ? (e.error?.status as string | undefined) : undefined;
      this.flash((s && ADMIN_ERRORS[s]) || 'הפעולה נכשלה', true);
    }
  }
}

