import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { EyeLoader } from '../../../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../../../shared/ui/icon/icon';
import { AdminGoal, PointsAdminApi } from '../../data/points-admin-api';

interface Row {
  threshold: number;
  title: string;
  message: string;
  reachedAt: string | null;
}

const FIELD: Record<string, string> = {
  target: 'היעד חייב להיות מספר חיובי.',
  threshold: 'כל אבן דרך: סף חיובי, לא מעל היעד, ובלי כפילויות.',
  title: 'לכל אבן דרך צריך כותרת (עד 120 תווים).',
  message: 'הודעת ההפתעה ארוכה מדי (עד 400 תווים).',
};

/** היעד המשפחתי: סך היעד ואבני הדרך (ההפתעה נחשפת לכולם כשמגיעים). מד ההתקדמות מתעדכן חי */
@Component({
  selector: 'app-goal-panel',
  imports: [EyeLoader, Icon],
  template: `
    @if (goal(); as g) {
      <section class="card lg">
        <h2>היעד המשפחתי</h2>
        <p class="muted">נספרות רק נקודות מפעילות (משימות, המשחק, בונוס). לא מתנות, לא החזרים ולא משתמשי בדיקה.
          @if (!g.enabled) { <strong class="warn-t">היעד כבוי: מדליקים ב"הדלקה והגדרות".</strong> }</p>
        <p class="big"><b>{{ g.progress.toLocaleString('he-IL') }}</b> מתוך {{ target().toLocaleString('he-IL') }} ({{ pct() }}%)</p>
        <div class="bar"><span [style.width.%]="pct()"></span></div>
      </section>
      <section class="card lg">
        <h2>אבני דרך</h2>
        <label>היעד <input type="number" min="1" [value]="target()" (input)="target.set(+$any($event.target).value)" /></label>
        <ul class="rows">
          @for (r of rows(); track $index; let i = $index) {
            <li class="mrow">
              <label>סף <input type="number" min="1" [value]="r.threshold" (input)="patch(i, 'threshold', +$any($event.target).value)" /></label>
              <label>כותרת <input type="text" maxlength="120" [value]="r.title" (input)="patch(i, 'title', $any($event.target).value)" /></label>
              <label class="wide">ההפתעה <small>נחשפת כשמגיעים</small>
                <input type="text" maxlength="400" [value]="r.message" (input)="patch(i, 'message', $any($event.target).value)" />
              </label>
              <span class="st">@if (r.reachedAt) { <span class="chip ok">הושגה</span> }</span>
              <button type="button" class="b btn danger" aria-label="הסרה" (click)="remove(i)"><app-icon name="trash" /></button>
            </li>
          }
        </ul>
        <div class="buttons">
          <button type="button" class="b btn" (click)="add()"><app-icon name="plus" /> אבן דרך</button>
          <button type="button" class="b lg gs press btn" [disabled]="busy()" (click)="save()">שמירה</button>
        </div>
        @if (error()) { <p class="error" role="alert">{{ error() }}</p> }
        @if (saved()) { <p class="muted" role="status">נשמר.</p> }
      </section>
    } @else {
      <app-eye-loader [size]="36" label="טוען" />
    }
  `,
  styleUrls: ['./points-admin-common.scss'],
  styles: `
    .big { margin: 6px 0; b { font-size: 28px; color: var(--color-gold); } }
    .bar { height: 12px; border-radius: 6px; background: rgba(255, 255, 255, 0.1); overflow: hidden; span { display: block; height: 100%; background: linear-gradient(90deg, #9a7634, #f2d698); } }
    .warn-t { color: var(--status-warn); }
    .rows { display: grid; gap: 10px; margin: 10px 0; padding: 0; list-style: none; }
    .mrow { display: grid; grid-template-columns: 120px minmax(140px, 1fr) minmax(200px, 2fr) auto auto; gap: 8px; align-items: end;
      padding: 10px; border-radius: 14px; background: rgba(255, 255, 255, 0.04); }
    @media (max-width: 900px) { .mrow { grid-template-columns: 1fr 1fr; .wide { grid-column: 1 / -1; } } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class GoalPanel {
  private readonly api = inject(PointsAdminApi);

  protected readonly goal = signal<AdminGoal | null>(null);
  protected readonly target = signal(70000);
  protected readonly rows = signal<Row[]>([]);
  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  protected readonly saved = signal(false);
  protected readonly pct = computed(() => {
    const g = this.goal();
    return g && this.target() > 0 ? Math.min(100, Math.round((100 * g.progress) / this.target())) : 0;
  });

  constructor() {
    void this.load();
  }

  protected patch<K extends keyof Row>(i: number, k: K, v: Row[K]): void {
    this.saved.set(false);
    this.rows.update((rs) => rs.map((r, j) => (j === i ? { ...r, [k]: v } : r)));
  }

  protected add(): void {
    const last = this.rows().at(-1)?.threshold ?? 0;
    this.rows.update((rs) => [...rs, { threshold: Math.min(this.target(), last + 10000), title: '', message: '', reachedAt: null }]);
  }

  protected remove(i: number): void {
    this.rows.update((rs) => rs.filter((_, j) => j !== i));
  }

  protected async save(): Promise<void> {
    this.busy.set(true);
    this.error.set(null);
    try {
      await this.api.saveGoal({
        target: Number(this.target()),
        milestones: this.rows().map((r) => ({ threshold: Number(r.threshold), title: r.title.trim(), message: r.message.trim() || null })),
      });
      this.saved.set(true);
      await this.load();
    } catch (e) {
      const field = e instanceof HttpErrorResponse ? (e.error?.field as string | undefined) : undefined;
      this.error.set((field && FIELD[field]) || 'השמירה נכשלה');
    } finally {
      this.busy.set(false);
    }
  }

  private async load(): Promise<void> {
    try {
      const g = await this.api.goal();
      this.goal.set(g);
      this.target.set(g.target);
      this.rows.set(g.milestones.map((m) => ({ threshold: m.threshold, title: m.title, message: m.message ?? '', reachedAt: m.reachedAt })));
    } catch {
      this.error.set('לא הצלחנו לטעון את היעד');
    }
  }
}
