import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, input, output, signal, untracked } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Icon } from '../../../../shared/ui/icon/icon';
import { MusicCommand, MusicQuestion, ShowApi, ShowState, utcMs } from '../../../show/data/show-api';

const PHASES = { Idle: 'לא פעיל', Intro: 'מסך המעבר', Asking: 'השאלה על המסך', Revealed: 'התשובה נחשפה' } as const;

const ERRORS: Record<string, string> = {
  Disabled: 'הגמר כבוי. מדליקים בניהול, "שאלות", טאב "גמר מוזיקלי".',
  NoMore: 'אין עוד שאלות שלא נחשפו. אפשר לעבור לזוכים.',
  AlreadyRevealed: 'השאלה כבר נחשפה. כדי להפעיל אותה שוב צריך קודם "ביטול תשובות".',
  NotFound: 'השאלה לא מוכנה (לא פעילה, או בלי תשובה נכונה).',
  NotAsking: 'אין שאלה פתוחה לחשיפה.',
};

/**
 * שלט הגמר המוזיקלי: מסך מעבר, הפעלת שאלה, עצירה והמשך של השיר, השמעה מחדש, חשיפה, דילוג על שאלה תקולה וסיום.
 * המנחה רואה כאן את התשובה הנכונה מראש (לא מופיעה במסך ובטלפונים לפני החשיפה).
 */
@Component({
  selector: 'app-music-panel',
  imports: [Icon, RouterLink],
  templateUrl: './music-panel.html',
  styleUrl: './music-panel.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MusicPanel {
  private readonly api = inject(ShowApi);

  readonly state = input.required<ShowState | null>();
  readonly stateChange = output<ShowState>();

  protected readonly questions = signal<MusicQuestion[] | null>(null);
  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  protected readonly confirm = signal<string | null>(null);
  private readonly now = signal(Date.now());

  protected readonly music = computed(() => this.state()?.music ?? null);
  protected readonly onScreen = computed(() => this.state()?.scene === 'music');
  protected readonly phase = computed(() => this.music()?.phase ?? 'Idle');
  protected readonly phaseLabel = computed(() => (this.onScreen() ? PHASES[this.phase()] : 'לא מוצג כרגע'));
  protected readonly current = computed(() => {
    const id = this.music()?.questionId;
    return id == null ? null : (this.questions()?.find((q) => q.questionId === id) ?? null);
  });
  protected readonly correctBody = computed(() => this.current()?.options.find((o) => o.isCorrect)?.body ?? null);
  private readonly offset = computed(() => {
    const s = this.music()?.serverNow;
    return s ? utcMs(s) - Date.now() : 0;
  });
  /** "התשובות נפתחות בעוד 4" / "נשארו 12 שניות" / "מושהה" */
  protected readonly clock = computed(() => {
    const m = this.music();
    if (!m || m.phase !== 'Asking') return null;
    if (m.holdMs != null) return 'מושהה לפני פתיחת התשובות';
    const now = this.now() + this.offset();
    const toOpen = Math.ceil((utcMs(m.opensAt) - now) / 1000);
    if (toOpen > 0) return `התשובות נפתחות בעוד ${toOpen} שניות`;
    const left = Math.ceil((utcMs(m.closesAt) - now) / 1000);
    return left > 0 ? `נשארו ${left} שניות למענה` : 'הזמן נגמר, החשיפה מיד';
  });
  protected readonly revealedCount = computed(() => this.questions()?.filter((q) => q.revealed).length ?? 0);

  constructor() {
    const t = setInterval(() => this.now.set(Date.now()), 500);
    inject(DestroyRef).onDestroy(() => clearInterval(t));
    // הרשימה (נחשפה / כמה ענו) מתעדכנת בכל שינוי בגמר
    let lastSeq = -1;
    effect(() => {
      const seq = this.music()?.seq ?? 0;
      if (seq === lastSeq) return;
      lastSeq = seq;
      untracked(() => void this.load());
    });
  }

  protected async load(): Promise<void> {
    try {
      this.questions.set(await this.api.musicQuestions());
    } catch {
      this.questions.update((q) => q ?? []);
    }
  }

  protected command(c: MusicCommand | 'show'): Promise<void> {
    return this.run(() => this.api.music(c));
  }

  protected ask(q: MusicQuestion): Promise<void> {
    return this.run(() => this.api.musicAsk(q.questionId));
  }

  /** דילוג על שאלה תקולה: מבטל את התשובות שלה וממשיך. לחיצה שנייה מאשרת */
  protected async skip(): Promise<void> {
    if (this.confirm() !== 'skip') return this.confirm.set('skip');
    this.confirm.set(null);
    await this.run(() => this.api.music('skip'));
  }

  protected async voidAnswers(q: MusicQuestion): Promise<void> {
    const key = `void:${q.questionId}`;
    if (this.confirm() !== key) return this.confirm.set(key);
    this.confirm.set(null);
    await this.run(() => this.api.musicVoid(q.questionId));
  }

  protected correctOf(q: MusicQuestion): string {
    return q.options.find((o) => o.isCorrect)?.body ?? '';
  }

  private async run(action: () => Promise<ShowState>): Promise<void> {
    this.busy.set(true);
    try {
      this.stateChange.emit(await action());
      this.error.set(null);
    } catch (e) {
      const body = e instanceof HttpErrorResponse ? e.error : null;
      if (body?.snapshot) this.stateChange.emit(body.snapshot as ShowState);
      this.error.set(ERRORS[body?.status] ?? 'הפעולה נכשלה.');
    } finally {
      this.busy.set(false);
      void this.load();
    }
  }
}
