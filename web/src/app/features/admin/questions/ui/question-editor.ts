import { HttpErrorResponse } from '@angular/common/http';
import {
  ChangeDetectionStrategy,
  Component,
  ElementRef,
  afterNextRender,
  computed,
  inject,
  input,
  linkedSignal,
  output,
  signal,
  viewChild,
} from '@angular/core';
import { ConfigStore } from '../../../../core/config/config-store';
import { Icon } from '../../../../shared/ui/icon/icon';
import { ContentApi } from '../../data/content-api';
import { AdminError, AdminQuestion, QuestionKind, QuestionsApi } from '../../data/questions-api';
import { AudioClip } from './audio-clip';
import { EyeLoader } from '../../../../shared/ui/eye-loader/eye-loader';

interface OptionDraft {
  optionId: number | null;
  body: string;
}

const LETTERS = ['א', 'ב', 'ג', 'ד', 'ה', 'ו'];
const MAX_OPTIONS = 6;

const ERRORS: Record<string, string> = {
  body: 'צריך לכתוב את השאלה (עד 500 תווים).',
  options: 'צריך 2 עד 6 תשובות, וכולן מלאות.',
  correct: 'צריך לסמן תשובה נכונה אחת.',
  timeLimitSec: 'זמן לשאלה: 5 עד 300 שניות, או ריק.',
  fact: 'העובדה ארוכה מדי (עד 600 תווים).',
  kind: 'שאלה שכבר נענתה לא עוברת בין המשחק לגמר.',
  audioUrl: 'צריך להעלות קובץ שמע.',
  clipStartSec: 'נקודת ההתחלה לא תקינה.',
  clipLenSec: 'אורך הקטע: 1 עד 600 שניות.',
  openAfterSec: 'פתיחת התשובות: 0 עד 120 שניות מתחילת הניגון.',
  multiplier: 'מכפיל: 1 עד 10, או ריק.',
  revealAudioUrl: 'צריך להעלות את הקובץ שיתנגן אחרי החשיפה.',
  revealStartSec: 'נקודת ההתחלה אחרי החשיפה לא תקינה.',
  revealLenSec: 'אורך הניגון אחרי החשיפה: 1 עד 900 שניות.',
};

/** מה רואים בתצוגה המקדימה של שאלת גמר */
type AudioStep = 'wait' | 'open' | 'reveal';

/** עריכת שאלה בחלון, עם תצוגה מקדימה כמו בטלפון. */
@Component({
  selector: 'app-question-editor',
  imports: [EyeLoader, Icon, AudioClip],
  templateUrl: './question-editor.html',
  styleUrl: './question-editor.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class QuestionEditor {
  private readonly api = inject(QuestionsApi);
  private readonly content = inject(ContentApi);
  private readonly config = inject(ConfigStore).config;
  private readonly dialog = viewChild.required<ElementRef<HTMLDialogElement>>('dialog');

  /** null = שאלה חדשה */
  readonly question = input.required<AdminQuestion | null>();
  /** הסוג לשאלה חדשה (לפי הטאב). שאלה קיימת שומרת את הסוג שלה */
  readonly newKind = input<QuestionKind>('Choice');
  /** מכפיל ברירת המחדל של הגמר (מההגדרות), לתצוגה */
  readonly defaultMultiplier = input(2);
  readonly saved = output<void>();
  readonly closed = output<void>();

  protected readonly letters = LETTERS;
  protected readonly maxOptions = MAX_OPTIONS;

  protected readonly body = linkedSignal(() => this.question()?.body ?? '');
  protected readonly fact = linkedSignal(() => this.question()?.fact ?? '');
  protected readonly imageUrl = linkedSignal(() => this.question()?.imageUrl ?? '');
  protected readonly timeLimit = linkedSignal(() => this.question()?.timeLimitSec?.toString() ?? '');
  protected readonly isActive = linkedSignal(() => this.question()?.isActive ?? true);
  protected readonly options = linkedSignal<OptionDraft[]>(() =>
    this.question()?.options.map((o) => ({ optionId: o.optionId, body: o.body })) ??
    [0, 1, 2, 3].map(() => ({ optionId: null, body: '' })),
  );
  protected readonly kind = linkedSignal<QuestionKind>(() => this.question()?.kind ?? this.newKind());
  protected readonly isAudio = computed(() => this.kind() === 'Audio');

  // שאלת גמר: הקובץ, הקטע, מתי נפתחות התשובות, מכפיל, ומה מתנגן אחרי החשיפה
  private readonly a = computed(() => this.question()?.audio ?? null);
  protected readonly audioUrl = linkedSignal(() => this.a()?.audioUrl ?? '');
  protected readonly clipStart = linkedSignal(() => this.a()?.clipStartSec ?? 0);
  protected readonly clipLen = linkedSignal(() => this.a()?.clipLenSec ?? 15);
  protected readonly openAfter = linkedSignal(() => (this.a()?.openAfterSec ?? 5).toString());
  protected readonly multiplier = linkedSignal(() => this.a()?.multiplier?.toString() ?? '');
  protected readonly isFinale = linkedSignal(() => this.a()?.isFinale ?? false);
  protected readonly revealOn = linkedSignal(() => this.a()?.revealLenSec != null);
  protected readonly revealOwnFile = linkedSignal(() => !!this.a()?.revealAudioUrl);
  protected readonly revealUrl = linkedSignal(() => this.a()?.revealAudioUrl ?? '');
  /** בלי נקודה שנשמרה: ממשיכים מסוף הקטע, וזזים איתו כשהקטע משתנה */
  protected readonly revealStart = linkedSignal(() => this.a()?.revealStartSec ?? this.clipStart() + this.clipLen());
  protected readonly revealLen = linkedSignal(() => this.a()?.revealLenSec ?? 20);
  protected readonly uploading = signal<'clip' | 'reveal' | null>(null);
  protected readonly audioStep = signal<AudioStep>('wait');
  /** הקובץ שמתנגן אחרי החשיפה (אותו קובץ, או קובץ אחר) */
  protected readonly revealSrc = computed(() => (this.revealOwnFile() ? this.revealUrl() : this.audioUrl()) || null);
  protected readonly effectiveMultiplier = computed(() => +this.multiplier() || this.defaultMultiplier());
  /** התשובות נפתחות אחרי שהקטע כבר נגמר: מותר, אבל כדאי לדעת */
  protected readonly openAfterClip = computed(() => this.isAudio() && +this.openAfter() > this.clipLen());

  protected readonly correct = linkedSignal(() => Math.max(0, this.question()?.options.findIndex((o) => o.isCorrect) ?? 0));

  protected readonly busy = signal(false);
  protected readonly serverError = signal<string | null>(null);
  protected readonly showAnswer = signal(false);

  /** בדיקה מקומית לפני שליחה (אותם כללים כמו בשרת) */
  protected readonly error = computed<string | null>(() => {
    const limit = this.timeLimit().trim();
    if (!this.body().trim() || this.body().length > 500) return ERRORS['body'];
    const opts = this.options();
    if (opts.length < 2 || opts.some((o) => !o.body.trim() || o.body.length > 200)) return ERRORS['options'];
    if (limit && (!/^\d+$/.test(limit) || +limit < 5 || +limit > 300)) return ERRORS['timeLimitSec'];
    if (this.fact().length > 600) return ERRORS['fact'];
    if (this.isAudio()) {
      const open = this.openAfter().trim(), mul = this.multiplier().trim();
      if (!this.audioUrl()) return ERRORS['audioUrl'];
      if (this.clipLen() < 1 || this.clipLen() > 600) return ERRORS['clipLenSec'];
      if (!/^\d+$/.test(open) || +open > 120) return ERRORS['openAfterSec'];
      if (mul && (!/^\d+$/.test(mul) || +mul < 1 || +mul > 10)) return ERRORS['multiplier'];
      if (this.revealOn() && this.revealOwnFile() && !this.revealUrl()) return ERRORS['revealAudioUrl'];
      if (this.revealOn() && (this.revealLen() < 1 || this.revealLen() > 900)) return ERRORS['revealLenSec'];
    }
    return null;
  });

  protected readonly previewSeconds = computed(() => +this.timeLimit() || this.config()?.secondsPerQuestion || 20);

  constructor() {
    afterNextRender(() => this.dialog().nativeElement.showModal());
  }

  protected setOption(i: number, body: string): void {
    this.options.update((list) => list.map((o, j) => (j === i ? { ...o, body } : o)));
  }

  protected addOption(): void {
    this.options.update((list) => (list.length < MAX_OPTIONS ? [...list, { optionId: null, body: '' }] : list));
  }

  protected removeOption(i: number): void {
    if (this.options().length <= 2) return;
    this.options.update((list) => list.filter((_, j) => j !== i));
    // התשובה הנכונה זזה עם המחיקה
    this.correct.update((c) => (c === i ? 0 : c > i ? c - 1 : c));
  }

  protected async save(): Promise<void> {
    if (this.error()) return;
    this.busy.set(true);
    this.serverError.set(null);
    try {
      await this.api.save({
        questionId: this.question()?.questionId ?? null,
        body: this.body().trim(),
        imageUrl: this.imageUrl().trim() || null,
        fact: this.fact().trim() || null,
        timeLimitSec: this.timeLimit().trim() ? +this.timeLimit() : null,
        isActive: this.isActive(),
        kind: this.kind(),
        audio: this.isAudio()
          ? {
              audioUrl: this.audioUrl(),
              clipStartSec: this.clipStart(),
              clipLenSec: this.clipLen(),
              openAfterSec: +this.openAfter(),
              multiplier: this.multiplier().trim() ? +this.multiplier() : null,
              revealAudioUrl: this.revealOn() && this.revealOwnFile() ? this.revealUrl() : null,
              // אותו שיר מסוף הקטע = ריק בשרת (ממשיך מהסוף גם אם הקטע ישתנה)
              revealStartSec:
                this.revealOn() && (this.revealOwnFile() || Math.abs(this.revealStart() - (this.clipStart() + this.clipLen())) > 0.05)
                  ? this.revealStart()
                  : null,
              revealLenSec: this.revealOn() ? this.revealLen() : null,
              isFinale: this.isFinale(),
            }
          : null,
        options: this.options().map((o, i) => ({ optionId: o.optionId, body: o.body.trim(), isCorrect: i === this.correct() })),
      });
      this.saved.emit();
    } catch (e) {
      const err = e instanceof HttpErrorResponse ? (e.error as AdminError) : null;
      this.serverError.set((err?.field && ERRORS[err.field]) || 'השמירה נכשלה. נסו שוב.');
    } finally {
      this.busy.set(false);
    }
  }

  /** העלאת קובץ שמע (עד 25MB) לקטע בשאלה או לניגון אחרי החשיפה */
  protected async upload(target: 'clip' | 'reveal', input: HTMLInputElement): Promise<void> {
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.uploading.set(target);
    this.serverError.set(null);
    try {
      const url = await this.content.uploadAudio(file);
      if (target === 'clip') {
        this.audioUrl.set(url);
        this.clipStart.set(0);
      } else this.revealUrl.set(url);
    } catch {
      this.serverError.set('העלאת הקובץ נכשלה. קבצי שמע עד 25MB (mp3, m4a, wav, ogg).');
    } finally {
      this.uploading.set(null);
    }
  }

  /** שאלת סיום: ברירת מחדל לקטע ארוך יותר אחרי החשיפה, לשירה משותפת */
  protected setFinale(on: boolean): void {
    this.isFinale.set(on);
    if (on && !this.revealOn()) {
      this.revealOn.set(true);
      this.revealLen.set(90);
    }
  }

  protected fileName(url: string): string {
    return decodeURIComponent(url.split('/').pop() ?? url);
  }

  protected close(): void {
    this.dialog().nativeElement.close();
  }
}
