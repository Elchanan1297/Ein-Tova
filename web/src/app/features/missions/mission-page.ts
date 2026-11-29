import { HttpErrorResponse } from '@angular/common/http';
import { DatePipe, NgComponentOutlet } from '@angular/common';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, input, signal, untracked } from '@angular/core';
import { RouterLink } from '@angular/router';
import { ConfigStore } from '../../core/config/config-store';
import { PointsApi } from '../../core/points/points-api';
import { MissionConfig, MissionDetail, STATUS_TEXT, SUBMIT_ERRORS, SubmitResult } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { WalletStore } from '../../core/points/wallet-store';
import { Coin } from '../../shared/ui/coin/coin';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../shared/ui/icon/icon';
import { MissionDraft, MissionInputContext, draftReady } from './inputs/mission-input';
import { MISSION_INPUTS } from './inputs/registry';
import { maxLength } from './inputs/text-input';
import { STATE_UI } from './mission-state';

interface StoredDraft {
  text: string;
  /** מפתח קבוע להגשה: ניסיון חוזר אחרי ניתוק לא יוצר הגשה כפולה */
  key: string;
}

const DRAFT_KEY = (id: number) => `eintova.missionDraft.${id}`;

/**
 * משימה אחת: תיאור, מצב אישי, ורכיב הקלט לפי הסוג (MISSION_INPUTS).
 * שליחה בלחיצה אחת. הטקסט נשמר כטיוטה מקומית, והמפתח נשאר עד שהשרת אישר שקיבל.
 */
@Component({
  selector: 'app-mission-page',
  imports: [RouterLink, DatePipe, NgComponentOutlet, Coin, EyeLoader, Icon],
  templateUrl: './mission-page.html',
  styleUrl: './mission-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class MissionPage {
  /** מה־route (/missions/:id) */
  readonly id = input.required<string>();

  protected readonly config = inject(ConfigStore);
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);
  private readonly wallet = inject(WalletStore);

  protected readonly detail = signal<MissionDetail | null>(null);
  protected readonly notFound = signal(false);
  protected readonly failed = signal(false);
  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  protected readonly done = signal<{ awarded: number; pending: boolean } | null>(null);
  protected readonly confirmCancel = signal(false);
  protected readonly draft = signal<MissionDraft>({ text: '', file: null, preview: null });
  protected readonly statusText = STATUS_TEXT;
  protected readonly ui = STATE_UI;

  private readonly missionId = computed(() => Number(this.id()));
  private storedKey: string | null = null;

  protected readonly mission = computed(() => this.detail()?.mission ?? null);
  protected readonly mconfig = computed<MissionConfig>(() => parseConfig(this.mission()?.configJson));
  protected readonly editable = computed(() => {
    const s = this.mission()?.state;
    return (s === 'Available' || s === 'Revision') && !this.config.pointsPaused();
  });
  protected readonly inputComponent = computed(() => {
    const m = this.mission();
    return m ? (MISSION_INPUTS[m.inputType] ?? null) : null;
  });
  protected readonly ctx = computed<MissionInputContext | null>(() => {
    const m = this.mission();
    if (!m) return null;
    return {
      mission: m,
      config: this.mconfig(),
      draft: this.draft,
      existingMediaUrl: m.state === 'Revision' ? (this.detail()?.mediaUrl ?? null) : null,
    };
  });
  protected readonly ready = computed(() => {
    const c = this.ctx();
    return !!c && draftReady(c.mission.inputType, this.draft(), !!c.existingMediaUrl, maxLength(c));
  });

  constructor() {
    effect(() => {
      this.missionId();
      this.live.wallet();
      this.live.missions();
      untracked(() => void this.load());
    });
    // הטיוטה (רק טקסט) נשמרת בכל שינוי
    effect(() => {
      const d = this.draft();
      const id = this.missionId();
      untracked(() => {
        if (!this.detail()) return;
        writeDraft(id, { text: d.text, key: this.key() });
      });
    });
    inject(DestroyRef).onDestroy(() => {
      const p = this.draft().preview;
      if (p) URL.revokeObjectURL(p);
    });
  }

  protected async submit(): Promise<void> {
    const m = this.mission();
    if (!m || !this.ready() || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    const d = this.draft();
    const kind = m.inputType === 'Audio' ? 'audio' : 'image';
    const payload = { text: d.text.trim() || null, file: d.file, kind } as const;
    try {
      const last = this.detail()?.last;
      const res =
        m.state === 'Revision' && last
          ? await this.api.resubmit(last.submissionId, payload)
          : await this.api.submit(m.missionId, this.key(), payload);
      this.finish(res);
    } catch (e) {
      this.error.set(errorText(e));
    } finally {
      this.busy.set(false);
    }
  }

  protected async cancel(): Promise<void> {
    const last = this.detail()?.last;
    if (!last) return;
    this.busy.set(true);
    try {
      await this.api.cancel(last.submissionId);
      this.confirmCancel.set(false);
      await this.load();
    } catch (e) {
      this.error.set(errorText(e));
    } finally {
      this.busy.set(false);
    }
  }

  private finish(res: SubmitResult): void {
    const approved = res.submissionStatus === 'Approved';
    this.done.set({ awarded: res.awarded ?? 0, pending: !approved });
    clearDraft(this.missionId());
    this.storedKey = null;
    const p = this.draft().preview;
    if (p) URL.revokeObjectURL(p);
    this.draft.set({ text: '', file: null, preview: null });
    void this.wallet.load();
    void this.load();
  }

  private key(): string {
    this.storedKey ??= readDraft(this.missionId())?.key ?? newKey();
    return this.storedKey;
  }

  private async load(): Promise<void> {
    try {
      const d = await this.api.mission(this.missionId());
      const first = this.detail() === null;
      this.detail.set(d);
      this.failed.set(false);
      if (first) this.restoreDraft(d);
    } catch (e) {
      if (e instanceof HttpErrorResponse && e.status === 404) this.notFound.set(true);
      else this.failed.set(this.detail() === null);
    }
  }

  /** טיוטה מקומית, ואם זה תיקון: מה שנשלח קודם */
  private restoreDraft(d: MissionDetail): void {
    const stored = readDraft(this.missionId());
    const text = stored?.text || (d.mission.state === 'Revision' ? (d.last?.payloadText ?? '') : '');
    this.draft.set({ text, file: null, preview: null });
  }
}

function parseConfig(json: string | null | undefined): MissionConfig {
  if (!json) return {};
  try {
    return JSON.parse(json) as MissionConfig;
  } catch {
    return {};
  }
}

function errorText(e: unknown): string {
  if (e instanceof HttpErrorResponse) {
    if (e.status === 0) return 'אין חיבור כרגע. מה שכתבת נשמר, נסו שוב בעוד רגע.';
    if (e.status === 429) return 'רגע, יותר מדי שליחות. נסו שוב בעוד דקה.';
    const status = (e.error as { status?: string } | null)?.status;
    if (status && SUBMIT_ERRORS[status]) return SUBMIT_ERRORS[status];
  }
  return 'משהו השתבש. מה שכתבת נשמר, נסו שוב.';
}

function newKey(): string {
  return typeof crypto !== 'undefined' && 'randomUUID' in crypto
    ? crypto.randomUUID()
    : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;
}

function readDraft(id: number): StoredDraft | null {
  try {
    const raw = localStorage.getItem(DRAFT_KEY(id));
    return raw ? (JSON.parse(raw) as StoredDraft) : null;
  } catch {
    return null;
  }
}

function writeDraft(id: number, d: StoredDraft): void {
  try {
    localStorage.setItem(DRAFT_KEY(id), JSON.stringify(d));
  } catch {
    // בלי אחסון: הטיוטה רק בזיכרון
  }
}

function clearDraft(id: number): void {
  try {
    localStorage.removeItem(DRAFT_KEY(id));
  } catch {
    // בלי אחסון
  }
}
