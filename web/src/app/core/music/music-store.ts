import { HttpErrorResponse } from '@angular/common/http';
import { DOCUMENT, DestroyRef, Injectable, computed, effect, inject, signal, untracked } from '@angular/core';
import { Router } from '@angular/router';
import { AuthStore } from '../auth/auth-store';
import { LockStore } from '../save-the-date/lock-store';
import { MusicApi, MusicLiveResponse, utcMs } from './music-api';

/** בזמן הגמר: בדיקה כל 3 שניות (גיבוי לחיבור החי), ו־2 שניות כשהחיבור נפל. אחרת פעם ב־30 שניות */
const ACTIVE_MS = 3000;
const ACTIVE_OFFLINE_MS = 2000;
const IDLE_MS = 30000;

/**
 * הגמר המוזיקלי בטלפון: המצב של המוזמן (מהשרת), עדכון חי דרך MusicChanged ב־/hubs/state,
 * וגיבוי בבדיקה תקופתית. רענון דף או ניתוק לא מאבדים כלום: המצב והתשובה נשמרים בשרת.
 * כשהגמר מתחיל, מי שלא באמצע המשחק עובר למסך הגמר.
 */
@Injectable({ providedIn: 'root' })
export class MusicStore {
  private readonly api = inject(MusicApi);
  private readonly auth = inject(AuthStore);
  private readonly lock = inject(LockStore);
  private readonly router = inject(Router);
  private readonly document = inject(DOCUMENT);

  readonly live = signal<MusicLiveResponse | null>(null);
  readonly state = computed(() => this.live()?.state ?? null);
  /** הגמר דלוק ובאמצע (מסך מעבר, שאלה או חשיפה) */
  readonly active = computed(() => {
    const s = this.state();
    return !!s?.enabled && s.phase !== 'Idle';
  });
  /** הבקשה האחרונה נכשלה (אין רשת): מציגים את המצב האחרון עם הודעה */
  readonly offline = signal(false);
  /** הפרש שעון השרת מהטלפון, לטיימר מדויק */
  readonly clockOffset = signal(0);
  readonly sending = signal(false);
  /** תשובה שנשלחה ועוד לא אושרה בשרת (מוצגת מיד) */
  readonly pending = signal<{ questionId: number; optionId: number } | null>(null);
  /** סיבה כשהמענה לא נקלט (למשל הזמן נגמר) */
  readonly answerError = signal<string | null>(null);

  private inflight: Promise<void> | null = null;
  private lastFetch = 0;
  private openTimer: ReturnType<typeof setTimeout> | undefined;
  private lastPhase: string | null = null;

  constructor() {
    // אירוע חי מהשרת (או חיבור מחדש): למשוך את המצב
    effect(() => {
      this.lock.musicSeq();
      const on = this.auth.isLoggedIn();
      untracked(() => {
        if (on) void this.refresh();
        else this.live.set(null);
      });
    });

    // גיבוי: בדיקה תקופתית, רק כשהאפליקציה גלויה
    const tick = setInterval(() => {
      if (!this.auth.isLoggedIn() || this.document.visibilityState !== 'visible') return;
      const every = this.active() ? (this.lock.hubConnected() ? ACTIVE_MS : ACTIVE_OFFLINE_MS) : IDLE_MS;
      if (Date.now() - this.lastFetch >= every) void this.refresh();
    }, 1000);
    const onVisible = () => {
      if (this.document.visibilityState === 'visible' && this.auth.isLoggedIn()) void this.refresh();
    };
    this.document.addEventListener('visibilitychange', onVisible);
    inject(DestroyRef).onDestroy(() => {
      clearInterval(tick);
      clearTimeout(this.openTimer);
      this.document.removeEventListener('visibilitychange', onVisible);
    });

    // הגמר התחיל: מעבר למסך הגמר (לא מי שבאמצע המשחק או כבר שם)
    effect(() => {
      const s = this.state();
      if (!s) return; // עוד לא הגיעה תשובה מהשרת
      const phase = s.enabled ? s.phase : 'Idle';
      const prev = this.lastPhase;
      this.lastPhase = phase;
      // רק במעבר חי מ"לא פעיל" לפעיל. מי שנכנס באמצע הגמר רואה את הפס ואת האריח, בלי להיגרר
      if (phase === 'Idle' || prev !== 'Idle') return;
      untracked(() => {
        const url = this.router.url;
        if (!url.startsWith('/music') && !url.startsWith('/game') && !url.startsWith('/admin') && !url.startsWith('/show'))
          void this.router.navigateByUrl('/music');
      });
    });
  }

  refresh(): Promise<void> {
    if (this.inflight) return this.inflight;
    this.lastFetch = Date.now();
    this.inflight = (async () => {
      try {
        const res = await this.api.live();
        this.clockOffset.set(utcMs(res.state.serverNow) - Date.now() || 0);
        this.live.set(res);
        this.offline.set(false);
        const p = this.pending();
        if (p && (res.state.questionId !== p.questionId || res.state.myOptionId != null || res.state.phase !== 'Asking')) this.pending.set(null);
        if (res.state.questionId !== this.answeredFor) this.answerError.set(null);
        this.scheduleOpen(res);
      } catch (e) {
        // 404/401: אין גמר או לא מחובר. בעיית רשת: נשארים עם המצב האחרון
        if (e instanceof HttpErrorResponse && (e.status === 401 || e.status === 404)) this.live.set(null);
        else this.offline.set(true);
      } finally {
        this.inflight = null;
      }
    })();
    return this.inflight;
  }

  private answeredFor: number | null = null;

  /** מענה. התשובה מוצגת מיד; השרת מחליט אם נקלטה (זמן, מענה כפול) */
  async answer(optionId: number): Promise<void> {
    const s = this.state();
    if (!s?.questionId || this.sending() || s.myOptionId != null || this.pending()) return;
    const questionId = s.questionId;
    this.answeredFor = questionId;
    this.pending.set({ questionId, optionId });
    this.answerError.set(null);
    this.sending.set(true);
    try {
      await this.api.answer(questionId, optionId);
    } catch (e) {
      const status = e instanceof HttpErrorResponse ? (e.error?.status as string | undefined) : undefined;
      if (status !== 'AlreadyAnswered') {
        this.pending.set(null);
        this.answerError.set(
          status === 'Closed' || status === 'NotActive' ? 'הזמן נגמר, התשובה לא נקלטה.'
          : status === 'NotOpen' ? 'עוד רגע. נסו שוב.'
          : e instanceof HttpErrorResponse && e.status === 0 ? 'אין חיבור. נסו שוב.'
          : 'התשובה לא נקלטה. נסו שוב.',
        );
      }
    } finally {
      this.sending.set(false);
      void this.refresh();
    }
  }

  /** אם האירוע של פתיחת התשובות מתעכב, בודקים לבד ברגע הפתיחה */
  private scheduleOpen(res: MusicLiveResponse): void {
    clearTimeout(this.openTimer);
    const s = res.state;
    if (s.phase !== 'Asking' || s.isOpen || !s.opensAt) return;
    const wait = utcMs(s.opensAt) - (Date.now() + this.clockOffset());
    if (wait > 0 && wait < 130_000) this.openTimer = setTimeout(() => void this.refresh(), wait + 250);
  }
}
