import { DOCUMENT, Injectable, effect, inject, signal, untracked } from '@angular/core';
import type { HubConnection } from '@microsoft/signalr';
import { AuthStore } from '../auth/auth-store';
import { ConfigStore } from '../config/config-store';

/** מתי לגבות במשיכה כשאין חיבור חי (וגם כשיש: אירוע שהוחמץ לא נשאר תקוע) */
const POLL_MS = 25_000;

/**
 * חיבור חי לנקודות (/hubs/points). האירועים בלי מטען: כל אחד מקדם מונה (signal),
 * והמסכים שמאזינים מושכים מחדש מהשרת. כך חיבור מחדש, משיכה כל 25 שניות וחזרה לאפליקציה
 * עושים בדיוק אותו דבר: מצב עדכני מהשרת, בלי להסתמך על אירועים שהוחמצו.
 * מתחבר רק כשהנקודות דלוקות והמוזמן מחובר.
 */
@Injectable({ providedIn: 'root' })
export class PointsLive {
  private readonly auth = inject(AuthStore);
  private readonly config = inject(ConfigStore);
  private readonly document = inject(DOCUMENT);

  /** היתרה או ההגשות השתנו */
  readonly wallet = signal(0);
  /** משימות נוספו / נפתחו / נסגרו, או שדגל השתנה */
  readonly missions = signal(0);
  /** התראה חדשה */
  readonly notifications = signal(0);
  /** מד היעד השתנה */
  readonly goal = signal(0);
  /** המכירה הפומבית / ההגרלות השתנו */
  readonly auction = signal(0);
  readonly raffle = signal(0);
  /** הפיד המשפחתי השתנה */
  readonly feed = signal(0);
  /** אבן דרך שהושגה עכשיו (לחגיגה קצרה). null אחרי שהוצגה */
  readonly milestone = signal<{ title: string; threshold: number; message: string | null } | null>(null);
  readonly connected = signal(false);

  private hub: HubConnection | null = null;
  private timer: ReturnType<typeof setInterval> | undefined;

  constructor() {
    effect(() => {
      const on = this.config.pointsEnabled() && this.auth.isLoggedIn();
      untracked(() => (on ? void this.start() : void this.stop()));
    });
    this.document.addEventListener('visibilitychange', () => {
      if (this.document.visibilityState === 'visible' && this.hub) this.bumpAll();
    });
  }

  private bumpAll(): void {
    this.wallet.update((n) => n + 1);
    this.missions.update((n) => n + 1);
    this.notifications.update((n) => n + 1);
    this.goal.update((n) => n + 1);
    this.auction.update((n) => n + 1);
    this.raffle.update((n) => n + 1);
    this.feed.update((n) => n + 1);
  }

  private async start(): Promise<void> {
    if (this.hub) return;
    this.timer = setInterval(() => {
      if (this.document.visibilityState === 'visible') this.bumpAll();
    }, POLL_MS);
    try {
      const { HubConnectionBuilder } = await import('@microsoft/signalr');
      if (this.hub) return;
      const hub = new HubConnectionBuilder()
        .withUrl('/hubs/points', { accessTokenFactory: () => this.auth.token() ?? '' })
        .withAutomaticReconnect()
        .build();
      hub.on('walletChanged', () => this.wallet.update((n) => n + 1));
      hub.on('submissionChanged', () => this.wallet.update((n) => n + 1));
      hub.on('notification', () => this.notifications.update((n) => n + 1));
      hub.on('goalChanged', () => this.goal.update((n) => n + 1));
      hub.on('auctionChanged', () => this.auction.update((n) => n + 1));
      hub.on('raffleChanged', () => this.raffle.update((n) => n + 1));
      hub.on('feedChanged', () => this.feed.update((n) => n + 1));
      hub.on('milestone', (m: { title: string; threshold: number; message: string | null }) => {
        this.milestone.set(m);
        this.goal.update((n) => n + 1);
        this.notifications.update((n) => n + 1);
      });
      hub.on('missionsChanged', () => {
        this.config.reload();
        this.missions.update((n) => n + 1);
      });
      hub.onreconnecting(() => this.connected.set(false));
      hub.onreconnected(() => {
        this.connected.set(true);
        this.bumpAll();
      });
      hub.onclose(() => this.connected.set(false));
      this.hub = hub;
      await hub.start();
      this.connected.set(true);
    } catch {
      // בלי חיבור חי: המשיכה כל 25 שניות ממשיכה
      this.connected.set(false);
    }
  }

  private async stop(): Promise<void> {
    clearInterval(this.timer);
    const hub = this.hub;
    this.hub = null;
    this.connected.set(false);
    await hub?.stop().catch(() => undefined);
  }
}
