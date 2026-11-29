import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, computed, effect, inject, signal, untracked } from '@angular/core';
import { RouterLink } from '@angular/router';
import { ConfigStore } from '../../core/config/config-store';
import { PointsApi } from '../../core/points/points-api';
import { Mission, MySubmission, STATUS_TEXT, TXN_TEXT, Txn } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { WalletStore } from '../../core/points/wallet-store';
import { Coin } from '../../shared/ui/coin/coin';
import { CountUp } from '../../shared/ui/count-up/count-up';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../shared/ui/icon/icon';
import { GoalMeter } from './ui/goal-meter';

type Tab = 'activity' | 'submissions';

/** הארנק: יתרה בולטת, מה נצבר ומה בבדיקה, כמה משימות מחכות, והיסטוריה (תנועות / הגשות) */
@Component({
  selector: 'app-wallet-page',
  imports: [RouterLink, DatePipe, Coin, CountUp, EyeLoader, Icon, GoalMeter],
  templateUrl: './wallet-page.html',
  styleUrl: './wallet-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class WalletPage {
  protected readonly store = inject(WalletStore);
  protected readonly config = inject(ConfigStore);
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);

  protected readonly tab = signal<Tab>('activity');
  protected readonly txns = signal<Txn[] | null>(null);
  protected readonly subs = signal<MySubmission[] | null>(null);
  protected readonly missions = signal<Mission[] | null>(null);
  protected readonly more = signal(true);
  protected readonly historyFailed = signal(false);
  protected readonly statusText = STATUS_TEXT;
  protected readonly txnText = TXN_TEXT;

  protected readonly waiting = computed(() => (this.missions() ?? []).filter((m) => m.state === 'Available' || m.state === 'Revision').length);

  constructor() {
    effect(() => {
      this.live.wallet();
      this.live.missions();
      untracked(() => void this.loadAll());
    });
  }

  protected async loadMore(): Promise<void> {
    const last = this.txns()?.at(-1)?.txnId;
    if (!last) return;
    const next = await this.api.transactions(last).catch(() => []);
    this.more.set(next.length >= 30);
    this.txns.update((t) => [...(t ?? []), ...next]);
  }

  private async loadAll(): Promise<void> {
    void this.store.load();
    try {
      const [txns, subs] = await Promise.all([this.api.transactions(), this.api.submissions()]);
      this.txns.set(txns);
      this.more.set(txns.length >= 30);
      this.subs.set(subs);
      this.historyFailed.set(false);
    } catch {
      this.historyFailed.set(this.txns() === null);
    }
    if (this.config.missionsEnabled()) this.missions.set(await this.api.missions().catch(() => null));
  }
}
