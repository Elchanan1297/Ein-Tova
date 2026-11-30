import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, signal, untracked } from '@angular/core';
import { ConfigStore } from '../../core/config/config-store';
import { newActionKey } from '../../core/points/action-key';
import { PointsApi } from '../../core/points/points-api';
import { ACTION_ERRORS, Auction } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { WalletStore } from '../../core/points/wallet-store';
import { Coin } from '../../shared/ui/coin/coin';
import { CountUp } from '../../shared/ui/count-up/count-up';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';

/**
 * המכירה הפומבית: הסכום הנוכחי, מי מוביל, ספירה לאחור (לפי שעון השרת), והצעה בלחיצה.
 * הצעה לא מחייבת: הנקודות נשמרות בצד, וחוזרות אם מישהו מציע יותר. רק הזוכה משלם בסוף.
 */
@Component({
  selector: 'app-auction-page',
  imports: [Coin, CountUp, EyeLoader],
  templateUrl: './auction-page.html',
  styleUrl: './auction-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class AuctionPage {
  protected readonly config = inject(ConfigStore);
  protected readonly wallet = inject(WalletStore);
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);

  protected readonly auction = signal<Auction | null | undefined>(undefined);
  protected readonly failed = signal(false);
  protected readonly amount = signal<number | null>(null);
  protected readonly confirming = signal<number | null>(null);
  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  private readonly now = signal(Date.now());
  /** הפרש בין שעון השרת לשעון הטלפון */
  private offset = 0;
  private key = newActionKey();

  protected readonly available = computed(() => {
    const w = this.wallet.wallet();
    const a = this.auction();
    // אם אני מוביל, ההצעה שלי משתחררת כשאני מעלה: היא נספרת כפנויה להצעה הבאה
    const mine = a?.iAmLeader ? (a.leaderBid ?? 0) : 0;
    return w ? w.balance - w.reserved + mine : 0;
  });
  protected readonly secondsLeft = computed(() => {
    const a = this.auction();
    if (!a || a.status !== 'Open') return 0;
    return Math.max(0, Math.round((Date.parse(a.endsAt + 'Z') - (this.now() + this.offset)) / 1000));
  });
  protected readonly clock = computed(() => {
    const s = this.secondsLeft();
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  });
  /** הצעות מהירות: המינימום, ועוד מדרגה או שתיים */
  protected readonly quick = computed(() => {
    const a = this.auction();
    return a ? [a.minNext, a.minNext + a.step, a.minNext + 2 * a.step].filter((n) => n <= this.available()) : [];
  });

  constructor() {
    const t = setInterval(() => this.now.set(Date.now()), 500);
    inject(DestroyRef).onDestroy(() => clearInterval(t));
    effect(() => {
      this.live.auction();
      untracked(() => void this.load());
    });
  }

  protected ask(amount: number): void {
    this.error.set(null);
    this.key = newActionKey();
    this.confirming.set(amount);
  }

  protected async bid(): Promise<void> {
    const a = this.auction();
    const amount = this.confirming();
    if (!a || !amount || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      await this.api.bid(a.auctionId, amount, this.key);
      this.confirming.set(null);
      this.amount.set(null);
      void this.wallet.load();
      await this.load();
    } catch (e) {
      this.error.set(errorText(e));
      await this.load();
    } finally {
      this.busy.set(false);
    }
  }

  private async load(): Promise<void> {
    try {
      const a = await this.api.auction();
      if (a) this.offset = Date.parse(a.serverNow + 'Z') - Date.now();
      this.auction.set(a);
      this.failed.set(false);
    } catch {
      this.failed.set(this.auction() === undefined);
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
