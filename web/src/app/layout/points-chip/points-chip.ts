import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, ElementRef, computed, effect, inject, signal, untracked, viewChild } from '@angular/core';
import { Router, RouterLink } from '@angular/router';
import { ConfigStore } from '../../core/config/config-store';
import { PointsApi } from '../../core/points/points-api';
import { AppNotification } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { WalletStore } from '../../core/points/wallet-store';
import { Coin } from '../../shared/ui/coin/coin';
import { CountUp } from '../../shared/ui/count-up/count-up';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../shared/ui/icon/icon';

/**
 * בפינה העליונה (מול כפתור ההשתקה): המטבע עם היתרה → הארנק, ופעמון התראות.
 * מוצג רק כשהנקודות דלוקות. נקודות חדשות: ספירה עולה וברק אחד על המטבע, בלי לולאה.
 */
@Component({
  selector: 'app-points-chip',
  imports: [RouterLink, Coin, CountUp, Icon, EyeLoader, DatePipe],
  template: `
    @if (on()) {
      <div class="bar">
        <a class="chip b lg press" routerLink="/me" [attr.aria-label]="label()">
          <app-coin [shine]="store.gain() > 0" />
          <b><app-count-up [value]="store.wallet()?.balance ?? 0" /></b>
          @if (store.gain() > 0) {
            <span class="gain" aria-hidden="true">+{{ store.gain() }}</span>
          }
        </a>
        <button
          type="button"
          class="bell b lg press"
          [attr.aria-label]="unread() ? 'התראות, ' + unread() + ' חדשות' : 'התראות'"
          aria-haspopup="dialog"
          (click)="open()"
        >
          <app-icon name="bell" />
          @if (unread()) {
            <span class="dot" dir="ltr" aria-hidden="true">{{ unread() > 9 ? '9+' : unread() }}</span>
          }
        </button>
      </div>

      <dialog #dlg class="panel lg" aria-labelledby="ntf-title" (click)="backdrop($event)" (close)="closed()">
        <header>
          <h2 id="ntf-title" tabindex="-1">התראות</h2>
          <button type="button" class="b x" aria-label="סגירה" (click)="dlg.close()"><app-icon name="x" /></button>
        </header>
        <!-- רק הרשימה גוללת, בתוך החלון המעוגל (הכותרת והסגירה קבועות) -->
        <div class="scroll">
        @if (items() === null) {
          <app-eye-loader [size]="36" label="טוען התראות" />
        } @else if (items()!.length === 0) {
          <p class="empty">עוד אין התראות. כשמשהו יקרה, נעדכן כאן.</p>
        } @else {
          <ul>
            @for (n of items(); track n.notificationId) {
              <li [class.new]="!n.readAt">
                <button type="button" class="b item" (click)="go(n)">
                  <strong>{{ n.title }}</strong>
                  @if (n.body) { <span>{{ n.body }}</span> }
                  <time>{{ n.createdAt + 'Z' | date: 'd/M HH:mm' }}</time>
                </button>
              </li>
            }
          </ul>
        }
        </div>
      </dialog>
    }
  `,
  styles: `
    :host { position: fixed; top: calc(14px + env(safe-area-inset-top)); right: 14px; z-index: 20; }
    .bar { display: flex; gap: 8px; align-items: center; }
    /* .lg חותך (overflow: hidden), והמונה וה־+N יוצאים מהגבול: מאפשרים להם לבלוט */
    .chip, .bell { overflow: visible; }
    .chip {
      position: relative;
      display: flex;
      align-items: center;
      gap: 8px;
      height: 40px;
      padding: 0 8px 0 14px;
      border-radius: var(--radius-pill);
      color: var(--color-gold);
      text-decoration: none;
      font: 700 17px var(--font-body);
      &::after { content: none; }
    }
    .gain {
      position: absolute;
      inset-inline-end: 6px;
      top: -14px;
      font-size: 14px;
      color: var(--color-gold);
      animation: gain-up 2.2s ease-out both;
    }
    @keyframes gain-up { from { opacity: 0; transform: translateY(8px); } 20% { opacity: 1; } to { opacity: 0; transform: translateY(-10px); } }
    .bell {
      position: relative;
      display: grid;
      place-items: center;
      width: 40px;
      height: 40px;
      border-radius: 50%;
      color: var(--color-gold);
      &::after { content: none; }
      app-icon { width: 20px; height: 20px; }
    }
    .dot {
      position: absolute;
      top: -3px;
      inset-inline-start: -3px;
      min-width: 18px;
      height: 18px;
      padding: 0 4px;
      border-radius: 9px;
      background: var(--color-gold);
      color: var(--color-midnight);
      font: 700 11px/18px var(--font-body);
      text-align: center;
    }
    dialog {
      width: min(92vw, 420px);
      max-height: min(80dvh, 640px);
      margin: calc(64px + env(safe-area-inset-top)) auto auto;
      padding: 0;
      border-radius: var(--radius-card);
      color: var(--color-cream);
      background-color: rgba(30, 34, 53, 0.94);
      overflow: hidden;
      &::after { content: none; }
      &::backdrop { background: rgba(10, 12, 22, 0.55); }
    }
    /* החלון לא גולל בעצמו: כותרת קבועה למעלה, והרשימה גוללת מתחתיה בתוך הגבול */
    dialog[open] { display: flex; flex-direction: column; }
    header {
      position: relative;
      flex: none;
      padding: 14px 56px 10px 16px;
      padding-inline: 16px 56px;
      border-bottom: 1px solid rgba(255, 255, 255, 0.06);
    }
    .scroll {
      flex: 1;
      min-height: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      /* מקום לפס הגלילה בתוך החלון, ורווח מהפינות המעוגלות */
      margin: 10px 6px 12px;
      padding: 0 10px 6px;
      scrollbar-width: thin;
      scrollbar-color: rgba(217, 182, 111, 0.45) transparent;
      &::-webkit-scrollbar { width: 6px; }
      &::-webkit-scrollbar-track { background: transparent; }
      &::-webkit-scrollbar-thumb { border-radius: 3px; background: rgba(217, 182, 111, 0.45); }
    }
    h2 { margin: 4px 0 0; font: 700 22px var(--font-display); color: var(--color-gold); outline: none; }
    /* סגירה בפינה העליונה (שמאל ב־RTL), כמו בכל חלון */
    .x {
      position: absolute;
      top: 8px;
      inset-inline-end: 8px;
      display: grid;
      place-items: center;
      width: 36px;
      height: 36px;
      border-radius: 50%;
      color: rgba(248, 243, 234, 0.7);
      transition: background-color 0.2s, color 0.2s;
      app-icon { width: 18px; height: 18px; }
      &:hover { background: rgba(255, 255, 255, 0.08); color: var(--color-cream); }
      &:focus-visible { outline: none; background: rgba(255, 255, 255, 0.12); color: var(--color-cream); }
    }
    ul { margin: 0; padding: 0; list-style: none; display: grid; gap: 6px; }
    li { border-radius: 14px; background: rgba(255, 255, 255, 0.05); &.new { background: rgba(217, 182, 111, 0.14); } }
    .item { display: grid; gap: 2px; width: 100%; padding: 12px 14px; }
    .item span { font-size: 15px; color: rgba(248, 243, 234, 0.85); }
    time { font-size: 12px; color: rgba(248, 243, 234, 0.55); }
    .empty { margin: 12px 0; color: rgba(248, 243, 234, 0.75); }
    @media (prefers-reduced-motion: reduce) { .gain { animation: none; opacity: 0; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PointsChip {
  protected readonly store = inject(WalletStore);
  private readonly config = inject(ConfigStore);
  private readonly live = inject(PointsLive);
  private readonly api = inject(PointsApi);
  private readonly router = inject(Router);
  private readonly dlg = viewChild<ElementRef<HTMLDialogElement>>('dlg');

  protected readonly on = computed(() => this.config.pointsEnabled() && this.store.wallet() !== null);
  protected readonly unread = computed(() => this.store.wallet()?.unread ?? 0);
  protected readonly items = signal<AppNotification[] | null>(null);
  protected readonly label = computed(
    () => `${this.store.wallet()?.balance ?? 0} ${this.config.currencyName()}. מעבר לארנק`,
  );

  constructor() {
    // התראה חדשה כשהחלון פתוח: מרעננים את הרשימה
    effect(() => {
      this.live.notifications();
      untracked(() => {
        if (this.dlg()?.nativeElement.open) void this.loadItems();
      });
    });
  }

  protected async open(): Promise<void> {
    const d = this.dlg()?.nativeElement;
    d?.showModal();
    // מיקוד על הכותרת ולא על כפתור הסגירה (אחרת מופיעה עליו מסגרת מיקוד כבר בפתיחה)
    d?.querySelector<HTMLElement>('#ntf-title')?.focus();
    await this.loadItems();
    const top = this.items()?.[0]?.notificationId;
    if (this.unread() && top) {
      await this.api.markRead(top).catch(() => undefined);
      void this.store.load();
    }
  }

  protected closed(): void {
    this.items.set(null);
  }

  protected backdrop(e: MouseEvent): void {
    if (e.target === this.dlg()?.nativeElement) this.dlg()?.nativeElement.close();
  }

  protected go(n: AppNotification): void {
    this.dlg()?.nativeElement.close();
    if (n.link?.startsWith('/')) void this.router.navigateByUrl(n.link);
  }

  private async loadItems(): Promise<void> {
    try {
      this.items.set((await this.api.notifications()).items);
    } catch {
      this.items.set([]);
    }
  }
}
