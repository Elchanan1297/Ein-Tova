import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, ElementRef, computed, effect, inject, signal, untracked, viewChild } from '@angular/core';
import { ConfigStore } from '../../core/config/config-store';
import { newActionKey } from '../../core/points/action-key';
import { PointsApi } from '../../core/points/points-api';
import { ACTION_ERRORS, MyRedemption, REDEMPTION_TEXT, Reward } from '../../core/points/points-models';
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
  protected readonly done = signal<{ name: string; pending: boolean } | null>(null);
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
      this.done.set({ name: r.name, pending: res.redemptionStatus === 'Pending' });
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
