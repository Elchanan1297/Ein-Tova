import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, computed, effect, inject, input, output, signal, untracked } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Icon } from '../../../../shared/ui/icon/icon';
import { MusicQuestion, ShowApi, ShowState } from '../../../show/data/show-api';

const ERRORS: Record<string, string> = {
  Disabled: 'הגמר כבוי. מדליקים בניהול, "שאלות", טאב "גמר מוזיקלי".',
  NoMore: 'אין עוד שאלות שלא נחשפו. אפשר לעבור לזוכים.',
  AlreadyRevealed: 'השאלה כבר נחשפה. כדי להפעיל אותה שוב צריך קודם "ביטול תשובות".',
  NotFound: 'השאלה לא מוכנה (לא פעילה, או בלי תשובה נכונה).',
  NotAsking: 'אין שאלה פתוחה לחשיפה.',
};

/**
 * רשימת שאלות הגמר בשלט: הפעלת שאלה מסוימת וביטול תשובות של שאלה שנחשפה.
 * השליטה השוטפת (הצעד הבא, עצירה, מההתחלה) בפס למעלה (live-controls).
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

  protected readonly music = computed(() => this.state()?.music ?? null);
  protected readonly onScreen = computed(() => this.state()?.scene === 'music');
  protected readonly revealedCount = computed(() => this.questions()?.filter((q) => q.revealed).length ?? 0);

  constructor() {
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

  protected ask(q: MusicQuestion): Promise<void> {
    return this.run(() => this.api.musicAsk(q.questionId));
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
