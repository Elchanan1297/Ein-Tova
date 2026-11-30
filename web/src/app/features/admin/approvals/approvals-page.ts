import { DatePipe } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, inject, signal } from '@angular/core';
import { SubmissionStatus } from '../../../core/points/points-models';
import { EyeLoader } from '../../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../../shared/ui/icon/icon';
import { GlassSelect, SelectOption } from '../../../shared/ui/select/glass-select';
import { GuestsApi } from '../data/guests-api';
import { connectPointsAdmin } from '../data/points-admin-live';
import { ADMIN_ERRORS, AdminMission, GiftMessage, HistoryRow, PointsAdminApi, QueueItem, Visibility } from '../data/points-admin-api';

const STATUS_TABS: { id: SubmissionStatus; label: string }[] = [
  { id: 'PendingApproval', label: 'ממתינים' },
  { id: 'RequiresRevision', label: 'אצל המשתתף לתיקון' },
  { id: 'Approved', label: 'אושרו' },
  { id: 'Rejected', label: 'לא צורפו' },
];

const VISIBILITY: SelectOption<Visibility>[] = [
  { value: 'Private', label: 'פרטי (ברירת מחדל)' },
  { value: 'Family', label: 'פיד משפחתי' },
  { value: 'Screen', label: 'מסך באולם' },
  { value: 'Album', label: 'אלבום לאבא' },
];

/** תבניות להחזרה לתיקון: לחיצה ממלאת את ההערה */
const NOTE_TEMPLATES = [
  'אפשר להוסיף עוד משפט או שניים?',
  'התמונה יצאה קצת חשוכה. אפשר לשלוח אחרת?',
  'ההקלטה לא נשמעת טוב. אפשר להקליט שוב במקום שקט?',
  'הקישור לא נפתח. אפשר לבדוק ולשלוח שוב?',
];

const LOCK_RENEW_MS = 4 * 60_000;

const DECISION_TEXT: Record<string, string> = {
  Approve: 'אושר',
  AutoApprove: 'אושר אוטומטית',
  Revise: 'נשלח לתיקון',
  Reject: 'לא צורף',
  Resubmit: 'הוגש מחדש',
  Cancel: 'בוטל על ידי המשתתף',
};

/**
 * מרכז האישורים (ביום האירוע: הכי עמוס). תור, תצוגה מקדימה מלאה, אישור מרוכז,
 * נעילה למנהל שפתח את הפריט, ומקלדת: A אישור, R תיקון, X לא לצרף, חצים לפריט הבא/הקודם.
 * אישור לא מפרסם: ברירת המחדל "פרטי", והפרסום נפרד.
 */
@Component({
  selector: 'app-approvals-page',
  imports: [DatePipe, EyeLoader, Icon, GlassSelect],
  templateUrl: './approvals-page.html',
  styleUrls: ['../points/ui/points-admin-common.scss', './approvals-page.scss'],
  host: { '(document:keydown)': 'key($event)' },
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class ApprovalsPage {
  private readonly api = inject(PointsAdminApi);

  protected readonly tabs = STATUS_TABS;
  protected readonly visibilityOptions = VISIBILITY;
  protected readonly templates = NOTE_TEMPLATES;
  protected readonly decisionText = DECISION_TEXT;

  /** הגשות למשימות, או הקדשות במתנות (שלב ב׳) */
  protected readonly section = signal<'submissions' | 'gifts'>('submissions');
  protected readonly giftMessages = signal<GiftMessage[] | null>(null);
  protected readonly giftPending = signal(0);
  protected readonly status = signal<SubmissionStatus>('PendingApproval');
  protected readonly missionFilter = signal<number>(0);
  protected readonly typeFilter = signal<string>('');
  protected readonly guestFilter = signal<number>(0);
  private readonly guests = signal<{ guestId: number; fullName: string }[]>([]);
  /** פרסום מתוזמן: יעד ושעה (מקומית, מהשדה datetime-local) */
  protected readonly schedTarget = signal<Visibility>('Family');
  protected readonly schedAt = signal('');
  protected readonly scheduleTargets = VISIBILITY.filter((v) => v.value !== 'Private');
  protected readonly items = signal<QueueItem[] | null>(null);
  protected readonly counts = signal<Partial<Record<SubmissionStatus, number>>>({});
  protected readonly missions = signal<AdminMission[]>([]);
  protected readonly selectedId = signal<number | null>(null);
  protected readonly checked = signal<Set<number>>(new Set());
  protected readonly history = signal<HistoryRow[] | null>(null);
  protected readonly lockedByOther = signal<string | null>(null);

  protected readonly note = signal('');
  protected readonly bonus = signal(0);
  protected readonly visibility = signal<Visibility>('Private');
  protected readonly mode = signal<'idle' | 'revise' | 'reject'>('idle');
  protected readonly busy = signal(false);
  protected readonly toast = signal<{ text: string; error: boolean } | null>(null);
  /** מחיקת הגשה: לחיצה ראשונה מבקשת אישור, ואפשר להשאיר את הנקודות */
  protected readonly confirmDelete = signal(false);
  protected readonly reverseOnDelete = signal(true);

  protected readonly missionOptions = computed<SelectOption<number>[]>(() => [
    { value: 0, label: 'כל המשימות' },
    ...this.missions().filter((m) => m.kind === 'Manual').map((m) => ({ value: m.missionId, label: m.title })),
  ]);
  protected readonly guestOptions = computed<SelectOption<number>[]>(() => [
    { value: 0, label: 'כל המשתתפים' },
    ...[...this.guests()].sort((a, b) => a.fullName.localeCompare(b.fullName, 'he')).map((g) => ({ value: g.guestId, label: g.fullName })),
  ]);
  protected readonly typeOptions: SelectOption<string>[] = [
    { value: '', label: 'כל הסוגים' },
    { value: 'LongText', label: 'טקסט ארוך' },
    { value: 'ShortText', label: 'טקסט קצר' },
    { value: 'Image', label: 'תמונה' },
    { value: 'Audio', label: 'הקלטה' },
    { value: 'SongLink', label: 'קישור לשיר' },
    { value: 'Choice', label: 'בחירה' },
    { value: 'SimpleConfirm', label: 'אישור פשוט' },
  ];
  protected readonly selected = computed(() => this.items()?.find((i) => i.submissionId === this.selectedId()) ?? null);
  protected readonly canAct = computed(() => this.selected()?.status === 'PendingApproval' && !this.lockedByOther() && !this.busy());

  private lockTimer: ReturnType<typeof setInterval> | undefined;
  private toastTimer: ReturnType<typeof setTimeout> | undefined;
  private lockedId: number | null = null;

  constructor() {
    void this.load();
    void this.api.missions().then((m) => this.missions.set(m)).catch(() => undefined);
    void inject(GuestsApi).list().then((r) => this.guests.set(r.guests)).catch(() => undefined);
    connectPointsAdmin(() => {
      void this.load();
      void this.loadGifts();
    });
    void this.loadGifts();
    inject(DestroyRef).onDestroy(() => {
      clearInterval(this.lockTimer);
      void this.release();
    });
  }

  protected async loadGifts(): Promise<void> {
    try {
      const r = await this.api.giftMessages('Pending');
      this.giftMessages.set(r.items);
      this.giftPending.set(r.pending);
    } catch {
      this.giftMessages.update((g) => g ?? []);
    }
  }

  protected async decideGift(g: GiftMessage, approve: boolean): Promise<void> {
    try {
      await this.api.giftMessageDecide(g.transferId, approve);
      this.flash(approve ? 'ההקדשה נשלחה למקבל' : 'ההקדשה הוסתרה (הנקודות נשארו)');
      await this.loadGifts();
    } catch (e) {
      this.flash(errorText(e), true);
    }
  }

  /** "הצג עכשיו" במסך באולם (רק להגשה שאושרה ופורסמה למסך) */
  protected async showNow(): Promise<void> {
    const s = this.selected();
    if (!s) return;
    try {
      await this.api.showOnScreen(s.submissionId);
      this.flash('מוצג עכשיו במסך');
    } catch {
      this.flash('לא הצלחנו להציג במסך', true);
    }
  }

  protected setStatus(s: SubmissionStatus): void {
    this.status.set(s);
    this.checked.set(new Set());
    void this.select(null);
    void this.load();
  }

  protected filtersChanged(): void {
    void this.load();
  }

  /** "כל ההגשות של..." מתוך הפריט */
  protected filterGuest(guestId: number): void {
    this.guestFilter.set(guestId);
    void this.select(null);
    void this.load();
  }

  /** פורסם, אבל השעה עוד לא הגיעה */
  protected scheduled(s: QueueItem): boolean {
    return s.visibility !== 'Private' && !!s.publishedAt && new Date(s.publishedAt + 'Z').getTime() > Date.now();
  }

  protected async schedule(): Promise<void> {
    const s = this.selected();
    const at = this.schedAt() ? new Date(this.schedAt()) : null;
    if (!s || !at || isNaN(at.getTime())) return this.flash('בחרו תאריך ושעה', true);
    if (at.getTime() <= Date.now()) return this.flash('השעה כבר עברה. אפשר לפרסם עכשיו.', true);
    try {
      await this.api.publish(s.submissionId, this.schedTarget(), at.toISOString());
      this.flash('הפרסום תוזמן');
      this.schedAt.set('');
      await this.load();
    } catch (e) {
      this.flash(errorText(e), true);
    }
  }

  async load(): Promise<void> {
    try {
      const r = await this.api.queue({
        status: this.status(),
        missionId: this.missionFilter() || null,
        guestId: this.guestFilter() || null,
        inputType: this.typeFilter() || null,
      });
      this.items.set(r.items);
      this.counts.set(Object.fromEntries(r.counts.map((c) => [c.status, c.count])));
      // פריט שנבחר ונעלם (טופל אצל מנהל אחר): חוזרים לרשימה
      if (this.selectedId() && !r.items.some((i) => i.submissionId === this.selectedId())) void this.select(null);
    } catch {
      this.flash('לא הצלחנו לטעון את התור', true);
      this.items.update((i) => i ?? []);
    }
  }

  protected async select(id: number | null): Promise<void> {
    if (id === this.selectedId()) return;
    await this.release();
    this.selectedId.set(id);
    this.mode.set('idle');
    this.confirmDelete.set(false);
    this.reverseOnDelete.set(true);
    this.note.set('');
    this.bonus.set(0);
    this.visibility.set(this.selected()?.visibility ?? 'Private');
    this.history.set(null);
    this.lockedByOther.set(null);
    if (id === null) return;
    void this.api.history(id).then((h) => this.selectedId() === id && this.history.set(h)).catch(() => this.history.set([]));
    if (this.selected()?.status === 'PendingApproval') await this.acquire(id);
  }

  protected toggleCheck(id: number, on: boolean): void {
    this.checked.update((s) => {
      const n = new Set(s);
      if (on) n.add(id);
      else n.delete(id);
      return n;
    });
  }

  protected checkAll(on: boolean): void {
    this.checked.set(on ? new Set((this.items() ?? []).filter((i) => i.status === 'PendingApproval').map((i) => i.submissionId)) : new Set());
  }

  protected async bulkApprove(): Promise<void> {
    const ids = [...this.checked()];
    if (!ids.length) return;
    this.busy.set(true);
    try {
      const res = await this.api.bulkApprove(ids);
      const ok = res.filter((r) => r.status === 'OK').length;
      const skipped = res.length - ok;
      this.flash(skipped ? `אושרו ${ok}. ${skipped} דולגו (טופלו או פתוחים אצל מנהל אחר)` : `אושרו ${ok}`);
      this.checked.set(new Set());
      await this.load();
    } catch {
      this.flash('האישור המרוכז נכשל', true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async approve(): Promise<void> {
    await this.decide('approve', this.note().trim() || null);
  }

  protected async confirmMode(): Promise<void> {
    if (this.mode() === 'revise') {
      if (!this.note().trim()) return this.flash('כתבו מה לתקן', true);
      await this.decide('revise', this.note().trim());
    } else if (this.mode() === 'reject') {
      await this.decide('reject', this.note().trim() || null);
    }
  }

  /** יש נקודות שאפשר לבטל: רק הגשה שאושרה וקיבלה נקודות */
  protected canReverse(s: QueueItem): boolean {
    return s.status === 'Approved' && (s.pointsAwarded ?? 0) + s.bonusPoints > 0;
  }

  protected async deleteSubmission(): Promise<void> {
    const s = this.selected();
    if (!s) return;
    if (!this.confirmDelete()) {
      this.confirmDelete.set(true);
      setTimeout(() => this.confirmDelete.set(false), 5000);
      return;
    }
    this.confirmDelete.set(false);
    this.busy.set(true);
    const reverse = this.canReverse(s) && this.reverseOnDelete();
    try {
      const r = await this.api.deleteSubmission(s.submissionId, reverse);
      this.flash(r.reversed ? `ההגשה נמחקה ובוטלו ${r.reversed} נקודות` : 'ההגשה נמחקה');
      this.selectedId.set(null);
      await this.load();
    } catch (e) {
      const st = e instanceof HttpErrorResponse ? e.error?.status : null;
      this.flash(st === 'Insufficient' ? 'הנקודות כבר נוצלו. אפשר למחוק בלי לבטל אותן (להוריד את הסימון).' : errorText(e), true);
    } finally {
      this.busy.set(false);
    }
  }

  protected async publish(v: Visibility): Promise<void> {
    const s = this.selected();
    if (!s) return;
    try {
      await this.api.publish(s.submissionId, v);
      this.flash(v === 'Private' ? 'הוסר מהפרסום' : 'פורסם');
      await this.load();
    } catch (e) {
      this.flash(errorText(e), true);
    }
  }

  protected next(step: 1 | -1): void {
    const list = this.items() ?? [];
    if (!list.length) return;
    const i = list.findIndex((x) => x.submissionId === this.selectedId());
    const n = list[Math.min(list.length - 1, Math.max(0, i + step))];
    void this.select(n.submissionId);
  }

  protected key(e: KeyboardEvent): void {
    const t = e.target as HTMLElement;
    if (this.section() !== 'submissions') return;
    if (t.closest('input, textarea, [contenteditable], dialog, app-select') || e.metaKey || e.ctrlKey || e.altKey) return;
    const k = e.key.toLowerCase();
    if (k === 'arrowdown' || k === 'arrowleft') { e.preventDefault(); this.next(1); }
    else if (k === 'arrowup' || k === 'arrowright') { e.preventDefault(); this.next(-1); }
    else if (!this.canAct()) return;
    else if (k === 'a') { e.preventDefault(); void this.approve(); }
    else if (k === 'r') { e.preventDefault(); this.mode.set('revise'); }
    else if (k === 'x') { e.preventDefault(); this.mode.set('reject'); }
  }

  protected useTemplate(t: string): void {
    this.note.set(t);
  }

  private async decide(decision: 'approve' | 'revise' | 'reject', note: string | null): Promise<void> {
    const s = this.selected();
    if (!s || !this.canAct()) return;
    this.busy.set(true);
    const list = this.items() ?? [];
    const idx = list.findIndex((x) => x.submissionId === s.submissionId);
    try {
      await this.api.decide(s.submissionId, decision, {
        note,
        bonus: decision === 'approve' ? Math.max(0, Number(this.bonus()) || 0) : 0,
        visibility: decision === 'approve' ? this.visibility() : 'Private',
        rowVersion: s.rowVersion,
      });
      this.lockedId = null;
      clearInterval(this.lockTimer);
      this.flash(decision === 'approve' ? 'אושר' : decision === 'revise' ? 'נשלח לתיקון' : 'סומן "לא נצרף"');
      // הפריט הבא בתור, בלי לחזור לרשימה
      const following = list[idx + 1] ?? list[idx - 1] ?? null;
      this.selectedId.set(null);
      await this.load();
      if (following && this.items()?.some((i) => i.submissionId === following.submissionId)) await this.select(following.submissionId);
    } catch (e) {
      this.flash(errorText(e), true);
      await this.load();
    } finally {
      this.busy.set(false);
    }
  }

  private async acquire(id: number): Promise<void> {
    try {
      const res = await this.api.lock(id);
      this.lockedId = id;
      if (res.rowVersion) this.items.update((list) => list?.map((i) => (i.submissionId === id ? { ...i, rowVersion: res.rowVersion! } : i)) ?? null);
      clearInterval(this.lockTimer);
      this.lockTimer = setInterval(async () => {
        const r = await this.api.lock(id).catch(() => null);
        if (r?.rowVersion) this.items.update((list) => list?.map((i) => (i.submissionId === id ? { ...i, rowVersion: r.rowVersion! } : i)) ?? null);
      }, LOCK_RENEW_MS);
    } catch (e) {
      const body = e instanceof HttpErrorResponse ? e.error : null;
      if (body?.status === 'LockedByOther') this.lockedByOther.set(body.lockedBy ?? 'מנהל אחר');
    }
  }

  private async release(): Promise<void> {
    clearInterval(this.lockTimer);
    const id = this.lockedId;
    this.lockedId = null;
    if (id) await this.api.unlock(id).catch(() => undefined);
  }

  private flash(text: string, error = false): void {
    clearTimeout(this.toastTimer);
    this.toast.set({ text, error });
    this.toastTimer = setTimeout(() => this.toast.set(null), 3200);
  }
}

function errorText(e: unknown): string {
  const s = e instanceof HttpErrorResponse ? (e.error?.status as string | undefined) : undefined;
  return (s && ADMIN_ERRORS[s]) || 'הפעולה נכשלה';
}
