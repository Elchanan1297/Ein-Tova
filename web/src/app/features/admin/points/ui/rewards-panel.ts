import { ImageField } from '../../ui/image-field';
import { DatePipe } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, ElementRef, computed, inject, signal, viewChild } from '@angular/core';
import { EyeLoader } from '../../../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../../../shared/ui/icon/icon';
import { connectPointsAdmin } from '../../data/points-admin-live';
import { ADMIN_ERRORS, AdminRedemption, AdminReward, PointsAdminApi } from '../../data/points-admin-api';

const STATUS_TEXT: Record<AdminRedemption['status'], string> = {
  Pending: 'מחכה לאישור',
  Approved: 'לאספקה',
  Delivered: 'נמסר',
  Rejected: 'נדחה',
};

interface RewardForm {
  rewardId: number | null;
  name: string;
  description: string;
  imageUrl: string;
  price: number;
  stock: string;
  maxPerParticipant: string;
  availableFrom: string;
  availableTo: string;
  requiresApproval: boolean;
  isActive: boolean;
  isSecret: boolean;
  sortOrder: number;
  /** תיבת הפתעה: שורה לכל תוכן, "טקסט | משקל" (משקל לא חובה) */
  surprise: string;
}

const EMPTY: RewardForm = {
  rewardId: null, name: '', description: '', imageUrl: '', price: 100, stock: '', maxPerParticipant: '1',
  availableFrom: '', availableTo: '', requiresApproval: false, isActive: false, isSecret: false, sortOrder: 0, surprise: '',
};

function surpriseToText(json: string | null): string {
  if (!json) return '';
  try {
    return (JSON.parse(json) as { text: string; weight?: number }[]).map((o) => (o.weight && o.weight !== 1 ? `${o.text} | ${o.weight}` : o.text)).join('\n');
  } catch {
    return '';
  }
}

function surpriseFromText(text: string): { text: string; weight: number }[] | null {
  const rows = text.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
    const [t, w] = l.split('|').map((x) => x.trim());
    return { text: t, weight: Math.max(1, Math.round(Number(w) || 1)) };
  });
  return rows.length ? rows : null;
}

/** תגמולים בחנות (יצירה ועריכה), ומימושים: אישור / דחייה (הנקודות חוזרות) / "נמסר" */
@Component({
  selector: 'app-rewards-panel',
  imports: [DatePipe, EyeLoader, Icon, ImageField],
  templateUrl: './rewards-panel.html',
  styleUrls: ['./points-admin-common.scss'],
  styles: `
    :host { display: grid; gap: 14px; }
    .list { display: grid; gap: 8px; margin: 0; padding: 0; list-style: none; }
    @media (min-width: 1280px) { .list.rewards { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
    .row { display: flex; flex-wrap: wrap; align-items: center; gap: 10px; &.off { opacity: 0.7; } }
    .row img { width: 56px; height: 56px; object-fit: cover; border-radius: 12px; }
    .main { display: grid; gap: 4px; flex: 1; min-width: 200px; }
    .meta { display: flex; flex-wrap: wrap; gap: 6px; }
    .tools { display: flex; flex-wrap: wrap; gap: 4px; .btn { min-height: 38px; padding: 6px 12px; background: rgba(255, 255, 255, 0.06); } .btn.gs { background-color: transparent; } }
    .grid2 { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 12px; }
    .filters { display: flex; flex-wrap: wrap; gap: 6px; }
    .filters .b { min-height: 38px; padding: 0 14px; border-radius: var(--radius-pill); background: rgba(255, 255, 255, 0.06); font-weight: 700;
      &[aria-pressed='true'] { background: rgba(217, 182, 111, 0.22); color: var(--color-gold); } }
    .note-in { min-width: 160px; flex: 1; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RewardsPanel {
  private readonly api = inject(PointsAdminApi);
  private readonly dialog = viewChild<ElementRef<HTMLDialogElement>>('dialog');

  protected readonly rewards = signal<AdminReward[] | null>(null);
  protected readonly redemptions = signal<AdminRedemption[] | null>(null);
  protected readonly filter = signal<'Pending' | 'Approved' | 'Delivered' | 'Rejected' | ''>('Pending');
  protected readonly counts = signal<Record<string, number>>({});
  protected readonly form = signal<RewardForm>(EMPTY);
  protected readonly notes = signal<Record<number, string>>({});
  protected readonly busy = signal(false);
  protected readonly toast = signal<{ text: string; error: boolean } | null>(null);
  protected readonly statusText = STATUS_TEXT;
  protected readonly shown = computed(() => (this.redemptions() ?? []).filter((r) => !this.filter() || r.status === this.filter()));
  private toastTimer: ReturnType<typeof setTimeout> | undefined;

  constructor() {
    void this.load();
    connectPointsAdmin(() => void this.load());
  }

  protected edit(r: AdminReward | null): void {
    this.form.set(
      r
        ? {
            rewardId: r.rewardId, name: r.name, description: r.description ?? '', imageUrl: r.imageUrl ?? '', price: r.price,
            stock: r.stock?.toString() ?? '', maxPerParticipant: r.maxPerParticipant?.toString() ?? '',
            availableFrom: toLocal(r.availableFrom), availableTo: toLocal(r.availableTo), requiresApproval: r.requiresApproval,
            isActive: r.isActive, isSecret: r.isSecret, sortOrder: r.sortOrder, surprise: surpriseToText(r.surpriseJson),
          }
        : EMPTY,
    );
    this.dialog()?.nativeElement.showModal();
  }

  protected patch<K extends keyof RewardForm>(k: K, v: RewardForm[K]): void {
    this.form.update((f) => ({ ...f, [k]: v }));
  }

  protected async save(): Promise<void> {
    const f = this.form();
    this.busy.set(true);
    try {
      await this.api.saveReward({
        rewardId: f.rewardId, name: f.name.trim(), description: f.description.trim() || null, imageUrl: f.imageUrl.trim() || null,
        price: Number(f.price), stock: f.stock.trim() ? Number(f.stock) : null,
        maxPerParticipant: f.maxPerParticipant.trim() ? Number(f.maxPerParticipant) : null,
        availableFrom: toIso(f.availableFrom), availableTo: toIso(f.availableTo), requiresApproval: f.requiresApproval,
        isActive: f.isActive, isSecret: f.isSecret, sortOrder: Number(f.sortOrder), surprise: surpriseFromText(f.surprise),
      });
      this.dialog()?.nativeElement.close();
      this.flash('נשמר');
      await this.load();
    } catch (e) {
      const field = e instanceof HttpErrorResponse ? (e.error?.field as string | undefined) : undefined;
      this.flash(field ? `שדה לא תקין: ${FIELD[field] ?? field}` : 'השמירה נכשלה', true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async remove(r: AdminReward): Promise<void> {
    await this.run(() => this.api.deleteReward(r.rewardId), 'נמחק');
  }

  protected async decide(r: AdminRedemption, d: 'approve' | 'reject' | 'deliver'): Promise<void> {
    const note = this.notes()[r.redemptionId]?.trim() || null;
    await this.run(() => this.api.redemptionDecide(r.redemptionId, d, note), d === 'approve' ? 'אושר' : d === 'deliver' ? 'סומן נמסר' : 'נדחה, הנקודות חזרו');
  }

  protected setNote(id: number, v: string): void {
    this.notes.update((n) => ({ ...n, [id]: v }));
  }

  private async load(): Promise<void> {
    try {
      const [rewards, red] = await Promise.all([this.api.rewards(), this.api.redemptions()]);
      this.rewards.set(rewards);
      this.redemptions.set(red.items);
      this.counts.set(Object.fromEntries(red.counts.map((c) => [c.status, c.count])));
    } catch {
      this.rewards.update((r) => r ?? []);
      this.redemptions.update((r) => r ?? []);
    }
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

  private flash(text: string, error = false): void {
    clearTimeout(this.toastTimer);
    this.toast.set({ text, error });
    this.toastTimer = setTimeout(() => this.toast.set(null), 3200);
  }
}

const FIELD: Record<string, string> = {
  name: 'שם', description: 'תיאור', price: 'מחיר', stock: 'מלאי', maxPerParticipant: 'מגבלה למשתתף',
  availableFrom: 'זמינות מ', availableTo: 'זמינות עד', imageUrl: 'תמונה', surprise: 'תיבת הפתעה (לכל שורה טקסט, עד 500 תווים)',
};

function toIso(local: string): string | null {
  if (!local) return null;
  const d = new Date(local);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
}

function toLocal(utc: string | null): string {
  if (!utc) return '';
  const d = new Date(utc.endsWith('Z') ? utc : utc + 'Z');
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
}
