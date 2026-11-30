import { ImageField } from '../../ui/image-field';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, inject, signal } from '@angular/core';
import { EyeLoader } from '../../../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../../../shared/ui/icon/icon';
import { connectPointsAdmin } from '../../data/points-admin-live';
import { ADMIN_ERRORS, AdminAuction, AdminRaffle, PointsAdminApi } from '../../data/points-admin-api';

const STATUS: Record<string, string> = {
  Draft: 'טיוטה', Open: 'פתוחה', Closed: 'נסגרה', Cancelled: 'בוטלה', Drawn: 'הוגרלה',
};

/**
 * שלב ג׳: מכירה פומבית (אחת פתוחה בכל רגע, נסגרת לבד בסוף הזמן), הגרלות (ההגרלה בשרת, פעם אחת),
 * ואלבום ברכות לאבא (ZIP). הסטטוס מתעדכן חי.
 */
@Component({
  selector: 'app-auctions-panel',
  imports: [EyeLoader, Icon, ImageField],
  templateUrl: './auctions-panel.html',
  styleUrls: ['./points-admin-common.scss'],
  styles: `
    :host { display: grid; gap: 14px; }
    .list { display: grid; gap: 8px; margin: 0; padding: 0; list-style: none; }
    .row { display: flex; flex-wrap: wrap; align-items: center; gap: 10px; padding: 10px; border-radius: 14px; background: rgba(255, 255, 255, 0.04); }
    .main { display: grid; gap: 4px; flex: 1; min-width: 220px; }
    .meta { display: flex; flex-wrap: wrap; gap: 6px; }
    .tools { display: flex; flex-wrap: wrap; gap: 4px; .btn { min-height: 38px; padding: 6px 12px; background: rgba(255, 255, 255, 0.06); } .btn.gs { background-color: transparent; } }
    .new { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 10px; align-items: end; .wide { grid-column: 1 / -1; } }
    .live { color: var(--color-gold); font-weight: 700; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class AuctionsPanel {
  private readonly api = inject(PointsAdminApi);

  protected readonly auctions = signal<AdminAuction[] | null>(null);
  protected readonly raffles = signal<AdminRaffle[] | null>(null);
  protected readonly status = STATUS;
  protected readonly now = signal(Date.now());
  protected readonly toast = signal<{ text: string; error: boolean } | null>(null);
  protected readonly confirm = signal<string | null>(null);
  protected readonly busy = signal(false);

  protected readonly a = signal({ title: '', description: '', imageUrl: '', startPrice: 100, step: 20, minutes: 5 });
  protected readonly r = signal({ title: '', description: '', imageUrl: '', ticketPrice: 20, maxTicketsPerGuest: 5, winnersCount: 1 });
  private toastTimer: ReturnType<typeof setTimeout> | undefined;

  constructor() {
    void this.load();
    connectPointsAdmin(() => void this.load(), 10_000);
    const t = setInterval(() => this.now.set(Date.now()), 1000);
    inject(DestroyRef).onDestroy(() => clearInterval(t));
  }

  protected left(endsAt: string | null): string {
    if (!endsAt) return '';
    const s = Math.max(0, Math.round((Date.parse(endsAt + 'Z') - this.now()) / 1000));
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  }

  protected winners(json: string | null): string {
    try {
      return json ? (JSON.parse(json) as { FullName: string }[]).map((w) => w.FullName).join(', ') : '';
    } catch {
      return '';
    }
  }

  protected patchA(k: string, v: unknown): void {
    this.a.update((x) => ({ ...x, [k]: v }));
  }

  protected patchR(k: string, v: unknown): void {
    this.r.update((x) => ({ ...x, [k]: v }));
  }

  protected async createAuction(): Promise<void> {
    const f = this.a();
    await this.run(
      () => this.api.saveAuction({
        title: f.title.trim(), description: f.description.trim() || null, imageUrl: f.imageUrl.trim() || null,
        startPrice: Number(f.startPrice), step: Number(f.step), durationSec: Math.round(Number(f.minutes) * 60),
      }),
      'נוצרה טיוטה. פותחים כשמוכנים.',
    );
    this.a.update((x) => ({ ...x, title: '', description: '', imageUrl: '' }));
  }

  protected async createRaffle(): Promise<void> {
    const f = this.r();
    await this.run(
      () => this.api.saveRaffle({
        title: f.title.trim(), description: f.description.trim() || null, imageUrl: f.imageUrl.trim() || null,
        ticketPrice: Number(f.ticketPrice), maxTicketsPerGuest: Number(f.maxTicketsPerGuest), winnersCount: Number(f.winnersCount),
      }),
      'נוצרה טיוטה. פותחים כשמוכנים.',
    );
    this.r.update((x) => ({ ...x, title: '', description: '', imageUrl: '' }));
  }

  /** פעולות שאי אפשר לבטל: לחיצה שנייה מאשרת */
  protected async auction(x: AdminAuction, action: 'open' | 'close' | 'cancel'): Promise<void> {
    if (action !== 'open' && !this.ask(`a${x.auctionId}${action}`)) return;
    await this.run(() => this.api.auctionAction(x.auctionId, action),
      action === 'open' ? 'המכירה נפתחה, כולם קיבלו התראה' : action === 'close' ? 'המכירה נסגרה' : 'המכירה בוטלה, השריון שוחרר');
  }

  protected async raffle(x: AdminRaffle, action: 'open' | 'cancel'): Promise<void> {
    if (action === 'cancel' && !this.ask(`r${x.raffleId}cancel`)) return;
    await this.run(() => this.api.raffleAction(x.raffleId, action), action === 'open' ? 'ההגרלה נפתחה' : 'ההגרלה בוטלה, הכרטיסים הוחזרו');
  }

  protected async draw(x: AdminRaffle): Promise<void> {
    if (!this.ask(`r${x.raffleId}draw`)) return;
    this.busy.set(true);
    try {
      const res = await this.api.drawRaffle(x.raffleId);
      const names = res.winners.map((w) => w.fullName).join(', ') || 'אין משתתפים';
      this.flash(res.alreadyDrawn ? `כבר הוגרלה קודם: ${names}` : `הזוכים: ${names}`);
      await this.load();
    } catch (e) {
      this.flash(errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async album(): Promise<void> {
    this.busy.set(true);
    try {
      const blob = await this.api.albumZip();
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `album-aba-${new Date().toISOString().slice(0, 10)}.zip`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 2000);
    } catch {
      this.flash('לא הצלחנו להכין את האלבום', true);
    } finally {
      this.busy.set(false);
    }
  }

  private ask(key: string): boolean {
    if (this.confirm() === key) {
      this.confirm.set(null);
      return true;
    }
    this.confirm.set(key);
    setTimeout(() => this.confirm() === key && this.confirm.set(null), 4000);
    return false;
  }

  private async load(): Promise<void> {
    try {
      const [a, r] = await Promise.all([this.api.auctions(), this.api.raffles()]);
      this.auctions.set(a);
      this.raffles.set(r);
    } catch {
      this.auctions.update((x) => x ?? []);
      this.raffles.update((x) => x ?? []);
    }
  }

  private async run(action: () => Promise<unknown>, ok: string): Promise<void> {
    this.busy.set(true);
    try {
      await action();
      this.flash(ok);
      await this.load();
    } catch (e) {
      this.flash(errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  private flash(text: string, error = false): void {
    clearTimeout(this.toastTimer);
    this.toast.set({ text, error });
    this.toastTimer = setTimeout(() => this.toast.set(null), 3500);
  }
}

function errorText(e: unknown): string {
  if (e instanceof HttpErrorResponse) {
    const b = e.error as { status?: string; field?: string } | null;
    if (b?.status === 'BadValue' && b.field) return `ערך לא תקין: ${b.field}`;
    if (b?.status && ADMIN_ERRORS[b.status]) return ADMIN_ERRORS[b.status];
  }
  return 'הפעולה נכשלה';
}
