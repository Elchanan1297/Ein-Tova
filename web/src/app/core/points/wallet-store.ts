import { Injectable, effect, inject, signal, untracked } from '@angular/core';
import { AuthStore } from '../auth/auth-store';
import { ConfigStore } from '../config/config-store';
import { PointsApi } from './points-api';
import { Wallet } from './points-models';
import { PointsLive } from './points-live';

/**
 * הארנק של המוזמן (יתרה, בבדיקה, התראות שלא נקראו). נטען מחדש בכל אירוע חי / משיכה.
 * gain: כמה נקודות נוספו מאז הטעינה הקודמת (לאנימציה העדינה בקבלה).
 */
@Injectable({ providedIn: 'root' })
export class WalletStore {
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);
  private readonly config = inject(ConfigStore);
  private readonly auth = inject(AuthStore);

  readonly wallet = signal<Wallet | null>(null);
  readonly failed = signal(false);
  /** תוספת אחרונה (0 = אין). מתאפס אחרי האנימציה */
  readonly gain = signal(0);
  private loading = false;

  constructor() {
    effect(() => {
      this.live.wallet();
      this.live.notifications();
      const on = this.config.pointsEnabled() && this.auth.isLoggedIn();
      untracked(() => {
        if (on) void this.load();
        else this.wallet.set(null);
      });
    });
  }

  async load(): Promise<void> {
    if (this.loading) return;
    this.loading = true;
    try {
      const next = await this.api.wallet();
      const prev = this.wallet();
      if (prev && next.balance > prev.balance) {
        this.gain.set(next.balance - prev.balance);
        setTimeout(() => this.gain.set(0), 2400);
      }
      this.wallet.set(next);
      this.failed.set(false);
    } catch {
      // נשארים עם הערך האחרון; שגיאה רק אם אין בכלל
      this.failed.set(this.wallet() === null);
    } finally {
      this.loading = false;
    }
  }
}
