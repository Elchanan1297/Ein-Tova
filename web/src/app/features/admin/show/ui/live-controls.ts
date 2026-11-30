import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, input, output, signal, untracked } from '@angular/core';
import { Icon } from '../../../../shared/ui/icon/icon';
import { MediaAction, MusicCommand, MusicQuestion, ShowApi, ShowState, utcMs } from '../../../show/data/show-api';
import { musicNextLabel } from '../../../show/show-keys';

const MUSIC_PHASES = { Idle: 'מוכן להתחלה', Intro: 'מסך המעבר', Asking: 'השאלה על המסך', Revealed: 'התשובה נחשפה' } as const;
const QUIZ_PHASES = { question: 'השאלה על המסך', reveal: 'התשובה נחשפה', done: 'החידון הסתיים' } as const;

const ERRORS: Record<string, string> = {
  Disabled: 'הגמר כבוי. מדליקים בניהול, "שאלות", טאב "גמר מוזיקלי".',
  NoMore: 'אין עוד שאלות בגמר. אפשר להכריז על הזוכה.',
  AlreadyRevealed: 'השאלה כבר נחשפה. כדי להפעיל אותה שוב: "ביטול תשובות" ברשימה למטה.',
  NotFound: 'השאלה לא מוכנה (לא פעילה, או בלי תשובה נכונה).',
  NotAsking: 'אין שאלה פתוחה לחשיפה.',
  NoQuestions: 'אין שאלות פעילות.',
};

/**
 * פס השליטה בראש השלט (דביק): מה במסך עכשיו, והכפתורים של המסך הזה בלבד.
 * גמר: כפתור אחד "הצעד הבא" (כמו Enter במסך), עצירה, מההתחלה, ושאלות הגמר כמספרים.
 * חידון: הקודמת / חשיפה / הבאה / אוטומטי. מסך עם קול: עצירה ומההתחלה.
 * על כל כפתור מופיע המקש המקביל במחשב של המצגת.
 */
@Component({
  selector: 'app-live-controls',
  imports: [Icon],
  templateUrl: './live-controls.html',
  styleUrl: './live-controls.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class LiveControls {
  private readonly api = inject(ShowApi);

  readonly state = input.required<ShowState | null>();
  readonly label = input('');
  /** במסך הנוכחי יש קול לעצור / להתחיל מחדש */
  readonly mediaOn = input(false);
  readonly stateChange = output<ShowState>();

  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  protected readonly confirmSkip = signal(false);
  private readonly now = signal(Date.now());

  protected readonly scene = computed(() => this.state()?.scene ?? null);
  protected readonly paused = computed(() => this.state()?.paused ?? false);

  // ---------- גמר ----------
  protected readonly questions = signal<MusicQuestion[]>([]);
  protected readonly music = computed(() => this.state()?.music ?? null);
  protected readonly phase = computed(() => this.music()?.phase ?? 'Idle');
  protected readonly phaseLabel = computed(() => MUSIC_PHASES[this.phase()]);
  protected readonly nextLabel = computed(() => musicNextLabel(this.phase()));
  protected readonly current = computed(() => {
    const id = this.music()?.questionId;
    return id == null ? null : (this.questions().find((q) => q.questionId === id) ?? null);
  });
  protected readonly correctBody = computed(() => this.current()?.options.find((o) => o.isCorrect)?.body ?? null);
  private readonly offset = computed(() => {
    const s = this.music()?.serverNow;
    return s ? utcMs(s) - Date.now() : 0;
  });
  protected readonly clock = computed(() => {
    const m = this.music();
    if (!m || m.phase !== 'Asking') return null;
    if (m.holdMs != null) return 'מושהה';
    const now = this.now() + this.offset();
    const toOpen = Math.ceil((utcMs(m.opensAt) - now) / 1000);
    if (toOpen > 0) return `התשובות נפתחות בעוד ${toOpen}`;
    const left = Math.ceil((utcMs(m.closesAt) - now) / 1000);
    return left > 0 ? `נשארו ${left} שניות` : 'החשיפה מיד';
  });

  // ---------- חידון ----------
  protected readonly quiz = computed(() => this.state()?.quiz ?? null);
  protected readonly quizLabel = computed(() => {
    const q = this.quiz();
    if (!q) return '';
    return q.phase === 'done' ? QUIZ_PHASES.done : `שאלה ${q.index} מתוך ${q.total} · ${QUIZ_PHASES[q.phase]}`;
  });
  protected readonly quizAnswer = computed(() => this.quiz()?.question?.options.find((o) => o.correct)?.body ?? null);

  constructor() {
    const t = setInterval(() => this.now.set(Date.now()), 500);
    inject(DestroyRef).onDestroy(() => clearInterval(t));
    // שאלות הגמר: בכניסה לגמר ובכל שינוי בו (נחשפה / כמה ענו)
    let lastSeq = -1;
    effect(() => {
      if (this.scene() !== 'music') return;
      const seq = this.music()?.seq ?? 0;
      if (seq === lastSeq) return;
      lastSeq = seq;
      untracked(() => void this.loadQuestions());
    });
  }

  private async loadQuestions(): Promise<void> {
    try {
      this.questions.set(await this.api.musicQuestions());
    } catch {
      /* נשארים עם הרשימה הקודמת */
    }
  }

  /** הצעד הבא בגמר: מתחילים → חשיפה → השאלה הבאה (כמו Enter במסך) */
  protected musicNext(): Promise<void> {
    return this.music$(this.phase() === 'Asking' ? 'reveal' : 'next');
  }

  protected music$(c: MusicCommand): Promise<void> {
    this.confirmSkip.set(false);
    return this.run(() => this.api.music(c));
  }

  protected ask(q: MusicQuestion): Promise<void> {
    return this.run(() => this.api.musicAsk(q.questionId));
  }

  protected async skip(): Promise<void> {
    if (!this.confirmSkip()) return this.confirmSkip.set(true);
    this.confirmSkip.set(false);
    await this.run(() => this.api.music('skip'));
  }

  protected quizDo(action: 'next' | 'prev' | 'reveal'): Promise<void> {
    return this.run(() => this.api.quiz(action));
  }

  protected quizAuto(): Promise<void> {
    return this.run(() => this.api.quizAuto(!this.quiz()?.auto));
  }

  protected media(action: MediaAction): Promise<void> {
    return this.run(() => this.api.media(action));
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
      setTimeout(() => this.error.set(null), 5000);
    } finally {
      this.busy.set(false);
      if (this.scene() === 'music') void this.loadQuestions();
    }
  }
}
