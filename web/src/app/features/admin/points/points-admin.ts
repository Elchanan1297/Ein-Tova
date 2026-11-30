import { DatePipe } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { TXN_TEXT } from '../../../core/points/points-models';
import { EyeLoader } from '../../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../../shared/ui/icon/icon';
import { connectPointsAdmin } from '../data/points-admin-live';
import { AuctionsPanel } from './ui/auctions-panel';
import { GoalPanel } from './ui/goal-panel';
import { RewardsPanel } from './ui/rewards-panel';
import { ADMIN_ERRORS, AdminTxn, PointsAdminApi, PointsDashboard, WalletRow } from '../data/points-admin-api';

type Tab = 'summary' | 'wallets' | 'rewards' | 'goal' | 'auctions' | 'settings';

interface SettingsForm {
  pointsEnabled: boolean;
  missionsEnabled: boolean;
  pointsLeaderboardEnabled: boolean;
  pointsCurrencyName: string;
  adminLockMinutes: number;
  missionMaxTextLength: number;
  pointsPausedWindows: string;
  rewardsEnabled: boolean;
  giftsEnabled: boolean;
  goalEnabled: boolean;
  flashEnabled: boolean;
  giftMin: number;
  giftMax: number;
  giftDailyLimit: number;
  giftAllowAnonymous: boolean;
  giftRequireApproval: boolean;
  auctionsEnabled: boolean;
  rafflesEnabled: boolean;
  auctionSnipeSec: number;
  auctionExtendSec: number;
}

const SETTING_ERRORS: Record<string, string> = {
  pointsCurrencyName: 'שם המטבע: עד 30 תווים.',
  adminLockMinutes: 'נעילה: בין 1 ל־60 דקות.',
  missionMaxTextLength: 'אורך טקסט: בין 50 ל־2000.',
  pointsPausedWindows: 'חלונות ההפסקה לא תקינים (JSON עם from / to, ו־to אחרי from).',
  giftMin: 'מתנה: המינימום בין 1 ל־100,000, ולא מעל המקסימום.',
  giftMax: 'מתנה: המקסימום בין 1 ל־100,000.',
  giftDailyLimit: 'מתנות ליום: בין 1 ל־100.',
  auctionSnipeSec: 'שניות אחרונות: בין 0 ל־600.',
  auctionExtendSec: 'הארכה: בין 0 ל־600 שניות.',
};

/**
 * נקודות: סיכום (בלי משתמשי בדיקה), יתרות והיסטוריה לכל מוזמן (בונוס, תיקון עם סיבה, ביטול תנועה, סימון בדיקה),
 * והגדרות: הדלקת המודולים, שם המטבע, הודעה לכולם ואיפוס נתוני בדיקה.
 */
@Component({
  selector: 'app-points-admin',
  imports: [DatePipe, RouterLink, EyeLoader, Icon, RewardsPanel, GoalPanel, AuctionsPanel],
  templateUrl: './points-admin.html',
  styleUrls: ['./ui/points-admin-common.scss', './points-admin.scss'],
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class PointsAdmin {
  private readonly api = inject(PointsAdminApi);

  protected readonly tab = signal<Tab>('summary');
  protected readonly dash = signal<PointsDashboard | null>(null);
  protected readonly wallets = signal<WalletRow[] | null>(null);
  protected readonly filter = signal('');
  protected readonly selected = signal<WalletRow | null>(null);
  protected readonly txns = signal<AdminTxn[] | null>(null);
  protected readonly form = signal<SettingsForm | null>(null);
  protected readonly saved = signal<SettingsForm | null>(null);
  protected readonly toast = signal<{ text: string; error: boolean } | null>(null);
  protected readonly busy = signal(false);
  protected readonly txnText = TXN_TEXT;

  // פעולה על מוזמן
  protected readonly adjKind = signal<'Bonus' | 'Adjust'>('Bonus');
  protected readonly adjAmount = signal(0);
  protected readonly adjReason = signal('');
  private adjKey = newKey();
  protected readonly reverseId = signal<number | null>(null);
  protected readonly reverseReason = signal('');

  // הודעה לכולם / איפוס
  protected readonly bTitle = signal('');
  protected readonly bBody = signal('');
  protected readonly confirmReset = signal(false);

  protected readonly filtered = computed(() => {
    const q = this.filter().trim();
    const all = this.wallets() ?? [];
    return q ? all.filter((w) => w.fullName.includes(q) || w.familyName.includes(q)) : all;
  });
  protected readonly dirty = computed(() => JSON.stringify(this.form()) !== JSON.stringify(this.saved()));

  private toastTimer: ReturnType<typeof setTimeout> | undefined;

  constructor() {
    void this.loadDash();
    void this.loadSettings();
    connectPointsAdmin(() => {
      void this.loadDash();
      if (this.tab() === 'wallets') void this.loadWallets();
    });
  }

  protected setTab(t: Tab): void {
    this.tab.set(t);
    if (t === 'wallets' && !this.wallets()) void this.loadWallets();
    if (t === 'summary') void this.loadDash();
  }

  protected patch<K extends keyof SettingsForm>(k: K, v: SettingsForm[K]): void {
    this.form.update((f) => (f ? { ...f, [k]: v } : f));
  }

  protected async saveSettings(): Promise<void> {
    const f = this.form();
    const s = this.saved();
    if (!f || !s) return;
    const changes: Record<string, string | null> = {};
    const str = (v: unknown) => (typeof v === 'boolean' ? (v ? '1' : '0') : v === '' ? null : String(v));
    for (const k of Object.keys(f) as (keyof SettingsForm)[]) if (f[k] !== s[k]) changes[k] = str(f[k]);
    this.busy.set(true);
    try {
      await this.api.saveSettings(changes);
      this.saved.set(f);
      this.flash('נשמר');
    } catch (e) {
      const field = e instanceof HttpErrorResponse ? (e.error?.field as string | undefined) : undefined;
      this.flash((field && SETTING_ERRORS[field]) || 'השמירה נכשלה', true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async open(w: WalletRow): Promise<void> {
    this.selected.set(w);
    this.txns.set(null);
    this.adjAmount.set(0);
    this.adjReason.set('');
    this.adjKey = newKey();
    this.reverseId.set(null);
    this.txns.set(await this.api.guestTxns(w.guestId).catch(() => []));
  }

  protected async adjust(): Promise<void> {
    const w = this.selected();
    if (!w) return;
    this.busy.set(true);
    try {
      await this.api.adjust({ guestId: w.guestId, kind: this.adjKind(), amount: Number(this.adjAmount()), reason: this.adjReason().trim(), key: this.adjKey });
      this.flash(this.adjKind() === 'Bonus' ? 'הבונוס נוסף' : 'התיקון נרשם');
      await this.refreshSelected();
    } catch (e) {
      this.flash(errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async reverse(): Promise<void> {
    const id = this.reverseId();
    if (!id) return;
    this.busy.set(true);
    try {
      await this.api.reverse(id, this.reverseReason().trim());
      this.flash('התנועה בוטלה בתנועה נגדית');
      this.reverseId.set(null);
      this.reverseReason.set('');
      await this.refreshSelected();
    } catch (e) {
      this.flash(errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async setTest(w: WalletRow, value: boolean): Promise<void> {
    try {
      await this.api.setTest(w.guestId, value);
      this.flash(value ? 'סומן כמשתמש בדיקה' : 'כבר לא משתמש בדיקה');
      await this.loadWallets();
      if (this.selected()?.guestId === w.guestId) this.selected.set(this.wallets()?.find((x) => x.guestId === w.guestId) ?? null);
    } catch (e) {
      this.flash(errorText(e), true);
    }
  }

  protected async broadcast(): Promise<void> {
    if (!this.bTitle().trim()) return;
    this.busy.set(true);
    try {
      const r = await this.api.broadcast(this.bTitle().trim(), this.bBody().trim() || null, null);
      this.flash(`נשלח ל־${r.sent}`);
      this.bTitle.set('');
      this.bBody.set('');
    } catch (e) {
      this.flash(errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  /** איפוס מלא: רק אחרי שכותבים את המילה */
  protected readonly resetWord = signal('');

  protected async resetAll(): Promise<void> {
    if (this.resetWord().trim() !== 'איפוס') return;
    this.busy.set(true);
    try {
      const r = await this.api.resetAll();
      this.resetWord.set('');
      this.flash(`האיפוס הושלם. נמחקו ${r.submissions} הגשות ו־${r.transactions} תנועות`);
      await this.loadDash();
      if (this.wallets()) await this.loadWallets();
    } catch (e) {
      this.flash(errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async resetTest(): Promise<void> {
    if (!this.confirmReset()) {
      this.confirmReset.set(true);
      setTimeout(() => this.confirmReset.set(false), 5000);
      return;
    }
    this.confirmReset.set(false);
    this.busy.set(true);
    try {
      const r = await this.api.resetTest();
      this.flash(`נמחקו נתוני ${r.guests} משתמשי בדיקה (${r.transactions} תנועות, ${r.submissions} הגשות)`);
      await this.loadDash();
      if (this.wallets()) await this.loadWallets();
    } catch (e) {
      this.flash(errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  private async refreshSelected(): Promise<void> {
    const w = this.selected();
    await this.loadWallets();
    if (w) {
      this.selected.set(this.wallets()?.find((x) => x.guestId === w.guestId) ?? w);
      this.txns.set(await this.api.guestTxns(w.guestId).catch(() => []));
    }
    this.adjKey = newKey();
    this.adjAmount.set(0);
    this.adjReason.set('');
  }

  private async loadDash(): Promise<void> {
    this.dash.set(await this.api.dashboard().catch(() => this.dash()));
  }

  private async loadWallets(): Promise<void> {
    this.wallets.set(await this.api.wallets().catch(() => this.wallets() ?? []));
  }

  private async loadSettings(): Promise<void> {
    try {
      const s = await this.api.settings();
      const f: SettingsForm = {
        pointsEnabled: s['pointsEnabled'] === '1',
        missionsEnabled: s['missionsEnabled'] === '1',
        pointsLeaderboardEnabled: s['pointsLeaderboardEnabled'] === '1',
        pointsCurrencyName: s['pointsCurrencyName'] ?? 'נקודות טובות',
        adminLockMinutes: Number(s['adminLockMinutes'] ?? 5),
        missionMaxTextLength: Number(s['missionMaxTextLength'] ?? 1000),
        pointsPausedWindows: s['pointsPausedWindows'] ?? '',
        rewardsEnabled: s['rewardsEnabled'] === '1',
        giftsEnabled: s['giftsEnabled'] === '1',
        goalEnabled: s['goalEnabled'] === '1',
        flashEnabled: s['flashEnabled'] === '1',
        giftMin: Number(s['giftMin'] ?? 10),
        giftMax: Number(s['giftMax'] ?? 500),
        giftDailyLimit: Number(s['giftDailyLimit'] ?? 5),
        giftAllowAnonymous: s['giftAllowAnonymous'] === '1',
        giftRequireApproval: s['giftRequireApproval'] !== '0',
        auctionsEnabled: s['auctionsEnabled'] === '1',
        rafflesEnabled: s['rafflesEnabled'] === '1',
        auctionSnipeSec: Number(s['auctionSnipeSec'] ?? 15),
        auctionExtendSec: Number(s['auctionExtendSec'] ?? 30),
      };
      this.form.set(f);
      this.saved.set(f);
    } catch {
      this.flash('לא הצלחנו לטעון את ההגדרות', true);
    }
  }

  private flash(text: string, error = false): void {
    clearTimeout(this.toastTimer);
    this.toast.set({ text, error });
    this.toastTimer = setTimeout(() => this.toast.set(null), 3500);
  }
}

function errorText(e: unknown): string {
  const s = e instanceof HttpErrorResponse ? (e.error?.status as string | undefined) : undefined;
  return (s && ADMIN_ERRORS[s]) || 'הפעולה נכשלה';
}

function newKey(): string {
  return typeof crypto !== 'undefined' && 'randomUUID' in crypto ? crypto.randomUUID() : `${Date.now()}-${Math.random()}`;
}
