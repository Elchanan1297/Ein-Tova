import { DatePipe } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, computed, effect, inject, signal, untracked } from '@angular/core';
import { ConfigStore } from '../../core/config/config-store';
import { newActionKey } from '../../core/points/action-key';
import { PointsApi } from '../../core/points/points-api';
import { ACTION_ERRORS, GiftReceived, GiftRecipient, GiftSent } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { WalletStore } from '../../core/points/wallet-store';
import { Coin } from '../../shared/ui/coin/coin';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../shared/ui/icon/icon';

/** הקדשות מוכנות: לחיצה ממלאת את הטקסט */
const TEMPLATES = ['מזל טוב!', 'איזה כיף לחגוג יחד', 'אוהבים אותך', 'לחיים!'];

/**
 * מתנה למשתתף אחר: בוחרים למי, כמה, ומוסיפים הקדשה קצרה. הנקודות עוברות מיד;
 * ההקדשה מגיעה למקבל אחרי אישור שלנו (אם ההגדרה פעילה). שלושה צעדים לכל היותר.
 */
@Component({
  selector: 'app-gift-page',
  imports: [DatePipe, Coin, EyeLoader, Icon],
  templateUrl: './gift-page.html',
  styleUrl: './gift-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class GiftPage {
  protected readonly config = inject(ConfigStore);
  protected readonly wallet = inject(WalletStore);
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);

  protected readonly templates = TEMPLATES;
  protected readonly recipients = signal<GiftRecipient[] | null>(null);
  protected readonly query = signal('');
  protected readonly to = signal<GiftRecipient | null>(null);
  protected readonly amount = signal(0);
  protected readonly message = signal('');
  protected readonly anonymous = signal(false);
  protected readonly confirming = signal(false);
  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  protected readonly sentTo = signal<{ name: string; amount: number; pending: boolean } | null>(null);
  protected readonly received = signal<GiftReceived[]>([]);
  protected readonly sent = signal<GiftSent[]>([]);
  private key = newActionKey();

  protected readonly min = computed(() => this.config.config()?.points?.giftMin ?? 10);
  protected readonly max = computed(() => this.config.config()?.points?.giftMax ?? 500);
  protected readonly allowAnonymous = computed(() => this.config.config()?.points?.giftAllowAnonymous === true);
  protected readonly available = computed(() => {
    const w = this.wallet.wallet();
    return w ? w.balance - w.reserved : 0;
  });
  /** סכומים מהירים בטווח המותר ובגבול היתרה */
  protected readonly quick = computed(() =>
    [20, 50, 100, 200].filter((n) => n >= this.min() && n <= this.max() && n <= this.available()),
  );
  protected readonly matches = computed(() => {
    const q = this.query().trim();
    const all = this.recipients() ?? [];
    if (!q) return [];
    return all.filter((r) => r.fullName.includes(q) || r.familyName.includes(q)).slice(0, 8);
  });
  protected readonly valid = computed(
    () => !!this.to() && this.amount() >= this.min() && this.amount() <= this.max() && this.amount() <= this.available(),
  );

  constructor() {
    void this.api.giftRecipients().then((r) => this.recipients.set(r)).catch(() => this.recipients.set([]));
    effect(() => {
      this.live.wallet();
      this.live.notifications();
      untracked(() => void this.loadHistory());
    });
  }

  protected pick(r: GiftRecipient): void {
    this.to.set(r);
    this.query.set('');
    this.error.set(null);
  }

  protected review(): void {
    if (!this.valid()) return;
    this.key = newActionKey();
    this.confirming.set(true);
  }

  protected async send(): Promise<void> {
    const to = this.to();
    if (!to || !this.valid() || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      const res = await this.api.sendGift(
        { toGuestId: to.guestId, amount: this.amount(), message: this.message().trim() || null, anonymous: this.anonymous() },
        this.key,
      );
      this.sentTo.set({ name: to.fullName, amount: this.amount(), pending: res.messageStatus === 'Pending' });
      this.to.set(null);
      this.amount.set(0);
      this.message.set('');
      this.anonymous.set(false);
      this.confirming.set(false);
      void this.wallet.load();
      await this.loadHistory();
    } catch (e) {
      this.error.set(errorText(e));
    } finally {
      this.busy.set(false);
    }
  }

  private async loadHistory(): Promise<void> {
    try {
      const g = await this.api.myGifts();
      this.received.set(g.received);
      this.sent.set(g.sent);
    } catch {
      // ההיסטוריה לא קריטית לשליחה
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
