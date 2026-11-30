import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, ElementRef, computed, effect, inject, signal, untracked, viewChild } from '@angular/core';
import { ConfigStore } from '../../core/config/config-store';
import { newActionKey } from '../../core/points/action-key';
import { PointsApi } from '../../core/points/points-api';
import { ACTION_ERRORS, MyRedemption, REDEMPTION_TEXT, Raffle, Reward } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { WalletStore } from '../../core/points/wallet-store';
import { Coin } from '../../shared/ui/coin/coin';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../shared/ui/icon/icon';

const STATE_TEXT: Record<Reward['state'], string> = {
  Available: '',
  Locked: 'עוד לא נפתח',
  Closed: 'נסגר',
  SoldOut: 'נגמר',
  LimitReached: 'כבר לקחת',
};

/**
 * חנות התגמולים: כרטיס לכל תגמול, ואישור לפני קנייה ("לקנות ב־X נקודות?").
 * תגמול שדורש אישור: הנקודות נשמרות בצד עד שהמנהל מאשר (ואם לא, הן חוזרות).
 */
@Component({
  selector: 'app-shop-page',
  imports: [Coin, EyeLoader, Icon],
  templateUrl: './shop-page.html',
  styleUrl: './shop-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class ShopPage {
  protected readonly config = inject(ConfigStore);
  protected readonly wallet = inject(WalletStore);
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);
  private readonly dialog = viewChild<ElementRef<HTMLDialogElement>>('confirm');

  protected readonly rewards = signal<Reward[] | null>(null);
  protected readonly mine = signal<MyRedemption[]>([]);
  protected readonly failed = signal(false);
  protected readonly picked = signal<Reward | null>(null);
  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  protected readonly done = signal<{ name: string; pending: boolean; reveal: string | null; revealImage: string | null } | null>(null);
  protected readonly raffles = signal<Raffle[]>([]);
  protected readonly ticketCount = signal<Record<number, number>>({});
  protected readonly raffleBusy = signal<number | null>(null);
  protected readonly raffleMsg = signal<{ id: number; text: string; error: boolean } | null>(null);
  private raffleKeys: Record<number, string> = {};
  protected readonly stateText = STATE_TEXT;
  protected readonly redemptionText = REDEMPTION_TEXT;
  private key = newActionKey();

  /** נקודות פנויות = יתרה פחות השמורות */
  protected readonly available = computed(() => {
    const w = this.wallet.wallet();
    return w ? w.balance - w.reserved : 0;
  });
  protected readonly after = computed(() => this.available() - (this.picked()?.price ?? 0));

  constructor() {
    effect(() => {
      this.live.wallet();
      this.live.missions();
      untracked(() => void this.load());
    });
    effect(() => {
      this.live.raffle();
      this.live.wallet();
      const on = this.config.rafflesEnabled();
      untracked(() => (on ? void this.loadRaffles() : this.raffles.set([])));
    });
  }

  protected count(r: Raffle): number {
    return this.ticketCount()[r.raffleId] ?? 1;
  }

  protected setCount(r: Raffle, n: number): void {
    const max = r.maxTicketsPerGuest - r.myTickets;
    this.ticketCount.update((c) => ({ ...c, [r.raffleId]: Math.max(1, Math.min(max, n)) }));
    delete this.raffleKeys[r.raffleId];
  }

  protected winners(r: Raffle): string[] {
    try {
      return r.winnersJson ? (JSON.parse(r.winnersJson) as { FullName: string }[]).map((w) => w.FullName) : [];
    } catch {
      return [];
    }
  }

  protected async buyTickets(r: Raffle): Promise<void> {
    if (this.raffleBusy()) return;
    const n = this.count(r);
    this.raffleBusy.set(r.raffleId);
    this.raffleMsg.set(null);
    this.raffleKeys[r.raffleId] ??= newActionKey();
    try {
      await this.api.buyTickets(r.raffleId, n, this.raffleKeys[r.raffleId]);
      delete this.raffleKeys[r.raffleId];
      this.raffleMsg.set({ id: r.raffleId, text: n === 1 ? 'כרטיס אחד בפנים. בהצלחה!' : `${n} כרטיסים בפנים. בהצלחה!`, error: false });
      void this.wallet.load();
      await this.loadRaffles();
    } catch (e) {
      this.raffleMsg.set({ id: r.raffleId, text: errorText(e), error: true });
    } finally {
      this.raffleBusy.set(null);
    }
  }

  private async loadRaffles(): Promise<void> {
    try {
      this.raffles.set(await this.api.raffles());
    } catch {
      // ההגרלות לא קריטיות לחנות
    }
  }

  protected open(r: Reward): void {
    this.picked.set(r);
    this.error.set(null);
    this.key = newActionKey();
    this.dialog()?.nativeElement.showModal();
  }

  protected close(): void {
    this.dialog()?.nativeElement.close();
  }

  protected async buy(): Promise<void> {
    const r = this.picked();
    if (!r || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      const res = await this.api.redeem(r.rewardId, this.key);
      this.done.set({ name: r.name, pending: res.redemptionStatus === 'Pending', reveal: res.revealText, revealImage: res.revealImageUrl });
      this.close();
      void this.wallet.load();
      await this.load();
    } catch (e) {
      this.error.set(errorText(e));
    } finally {
      this.busy.set(false);
    }
  }

  private async load(): Promise<void> {
    // רק הגרלות דלוקות (בלי חנות): אין מה לטעון כאן
    if (!this.config.rewardsEnabled()) {
      this.rewards.set([]);
      this.mine.set([]);
      return;
    }
    try {
      const [rewards, mine] = await Promise.all([this.api.rewards(), this.api.myRedemptions()]);
      this.rewards.set(rewards);
      this.mine.set(mine);
      this.failed.set(false);
    } catch {
      this.failed.set(this.rewards() === null);
    }
  }
}

function errorText(e: unknown): string {
  if (e instanceof HttpErrorResponse) {
    if (e.status === 0) return 'אין חיבור כרגע. נסו שוב בעוד רגע.';
    if (e.status === 429) return 'רגע, יותר מדי פעולות. נסו שוב בעוד דקה.';
    const s = (e.error as { status?: string } | null)?.status;
    if (s && ACTION_ERRORS[s]) return ACTION_ERRORS[s];
  }
  return 'משהו השתבש. נסו שוב.';
}
