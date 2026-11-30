import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, computed, inject, signal } from '@angular/core';
import { ConfigStore } from '../../../core/config/config-store';
import { Icon, IconName } from '../../../shared/ui/icon/icon';
import { AdminGreeting, ContentApi, uploadError } from '../data/content-api';
import { canPlayVideo } from '../../../shared/util/youtube';
import { MediaAction, PlainScene, ShowApi, ShowState } from '../../show/data/show-api';
import { LiveControls } from './ui/live-controls';
import { MusicPanel } from './ui/music-panel';
import { NarrationsPanel } from './ui/narrations-panel';
import { SlidesPanel } from './ui/slides-panel';
import { MediaSrcPipe } from '../../../shared/util/media-src';

const PHASES = { question: 'השאלה על המסך', reveal: 'התשובה נחשפה', done: 'החידון הסתיים' } as const;

/** המסכים בשלט, עם המקש המקביל במחשב של המצגת */
const SCENES: { scene: PlainScene; label: string; icon: IconName; key: string }[] = [
  { scene: 'opening', label: 'פתיחת האירוע', icon: 'mic', key: '0' },
  { scene: 'welcome', label: 'פתיחה', icon: 'home', key: '1' },
  { scene: 'leaderboard', label: 'לוח תוצאות', icon: 'trophy', key: '2' },
  { scene: 'greetings', label: 'ברכות', icon: 'play', key: '3' },
  { scene: 'quiz', label: 'חידון', icon: 'question', key: '4' },
  { scene: 'stats', label: 'סטטיסטיקות', icon: 'sparkles', key: '5' },
  { scene: 'goal', label: 'יעד משפחתי', icon: 'coin', key: '6' },
  { scene: 'wall', label: 'קיר ברכות', icon: 'heart', key: '7' },
  { scene: 'auction', label: 'מכירה פומבית', icon: 'trophy', key: '8' },
  { scene: 'raffle', label: 'הגרלה', icon: 'gift', key: '9' },
  { scene: 'music', label: 'גמר מוזיקלי', icon: 'music', key: 'M' },
];

/** שלט למצגת: מה מוצג עכשיו במסך הגדול, והכרזת זוכה. עובד גם מהטלפון. */
@Component({
  selector: 'app-show-control',
  imports: [Icon, NarrationsPanel, SlidesPanel, MusicPanel, MediaSrcPipe, LiveControls],
  templateUrl: './show-control.html',
  styleUrl: './show-control.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class ShowControl {
  private readonly api = inject(ShowApi);
  private readonly config = inject(ConfigStore);
  private readonly content = inject(ContentApi);
  /** הסטטיסטיקות במסך נפתחות רק אחרי "סיום המשחק ופרסום" */
  protected readonly published = this.config.resultsPublished;

  protected readonly scenes = SCENES;
  protected readonly state = signal<ShowState | null>(null);
  protected readonly busy = signal(false);
  protected readonly confirmWinner = signal(false);
  protected readonly message = signal<{ ok: boolean; text: string } | null>(null);

  // פתיחת האירוע
  protected readonly audioUrl = signal<string | null>(null);
  protected readonly title = signal('');
  protected readonly lines = signal('');
  protected readonly uploading = signal(false);
  protected readonly savingOpening = signal(false);
  protected readonly openingMessage = signal<{ ok: boolean; text: string } | null>(null);

  // ברכות על המסך
  protected readonly greetings = signal<AdminGreeting[]>([]);
  protected readonly canPlay = canPlayVideo;
  /** שלבים עם קריינות (מהכרטיס "קריינות לשלבים") */
  protected readonly narrated = signal<ReadonlySet<string>>(new Set());
  /** עצירה/המשך ומההתחלה: בפתיחה, בברכות, בשקופית, ובכל שלב עם קריינות */
  protected readonly mediaOn = computed(() => {
    const scene = this.state()?.scene ?? '';
    // בגמר יש עצירה ו"מההתחלה" משלו (בכרטיס הגמר)
    if (scene === 'music') return false;
    return scene === 'opening' || scene === 'greetings' || scene === 'slide' || this.narrated().has(scene);
  });

  protected readonly currentLabel = computed(() => {
    const scene = this.state()?.scene;
    if (scene === 'quiz') return 'חידון';
    if (scene === 'slide') return 'שקופית';
    if (scene === 'music') return 'גמר מוזיקלי';
    return scene === 'winner' ? 'הכרזת זוכה' : (SCENES.find((s) => s.scene === scene)?.label ?? '');
  });
  protected readonly winnerNames = computed(() => {
    const s = this.state();
    return s?.scene === 'winner' && s.winner ? s.winner.families.map((f) => f.name).join(' ו') : null;
  });

  protected readonly quiz = computed(() => this.state()?.quiz ?? null);
  protected readonly quizOnScreen = computed(() => this.state()?.scene === 'quiz');
  protected readonly phaseLabel = computed(() => {
    const q = this.quiz();
    return q ? PHASES[q.phase] : '';
  });
  /** אחרי החשיפה: התשובה הנכונה, כדי שהמנחה יוכל לדבר עליה */
  protected readonly correctAnswer = computed(() => this.quiz()?.question?.options.find((o) => o.correct)?.body ?? null);

  constructor() {
    void this.refresh();
    void this.loadOpening();
    void this.loadGreetings();
    this.config.reload();
    // אם המשחק הסתיים ופורסם ממסך אחר: כפתור הסטטיסטיקות נפתח תוך כמה שניות
    const configTimer = setInterval(() => this.config.reload(), 8000);
    inject(DestroyRef).onDestroy(() => clearInterval(configTimer));
    // אם מישהו אחר (או המקלדת במחשב של המצגת, או הטיימר בחידון) שינה משהו
    const timer = setInterval(() => void this.refresh(), 2000);
    inject(DestroyRef).onDestroy(() => clearInterval(timer));
  }

  /** חידון: start = מההתחלה, show = להציג (ממשיך מאיפה שעצרנו) */
  protected async quizAction(action: 'start' | 'next' | 'prev' | 'reveal' | 'show'): Promise<void> {
    await this.run(
      () => (action === 'show' ? this.api.setScene('quiz') : this.api.quiz(action)),
      'הפעולה נכשלה.',
      'אין שאלות פעילות. מוסיפים בניהול, "שאלות".',
    );
  }

  protected async toggleAuto(): Promise<void> {
    await this.run(() => this.api.quizAuto(!this.quiz()?.auto));
  }

  protected async setScene(scene: PlainScene): Promise<void> {
    if (scene === 'music') {
      await this.run(() => this.api.music('show'), 'הפעולה נכשלה.', 'הפעולה נכשלה.', 'הגמר כבוי. מדליקים בניהול, "שאלות", טאב "גמר מוזיקלי".');
      return;
    }
    await this.run(() => this.api.setScene(scene), 'הפעולה נכשלה.', 'אין שאלות פעילות. מוסיפים בניהול, "שאלות".');
  }

  protected async media(action: MediaAction): Promise<void> {
    await this.run(() => this.api.media(action));
  }

  protected async showGreeting(id: number | null): Promise<void> {
    await this.run(() => this.api.showGreeting(id));
  }

  protected async pickAudio(e: Event): Promise<void> {
    const input = e.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.uploading.set(true);
    try {
      this.audioUrl.set(await this.content.uploadAudio(file));
      await this.saveOpening('הקריינות עלתה ונשמרה.');
    } catch (err) {
      this.openingMessage.set({ ok: false, text: uploadError(err instanceof HttpErrorResponse ? err.error?.status : undefined) });
    } finally {
      this.uploading.set(false);
    }
  }

  protected async removeAudio(): Promise<void> {
    this.audioUrl.set(null);
    await this.saveOpening('הקריינות הוסרה.');
  }

  protected async saveOpening(okText = 'נשמר.'): Promise<void> {
    this.savingOpening.set(true);
    try {
      const o = await this.api.saveOpening({ audioUrl: this.audioUrl() ?? '', title: this.title(), lines: this.lines() });
      this.fillOpening(o);
      this.openingMessage.set({ ok: true, text: okText });
    } catch {
      this.openingMessage.set({ ok: false, text: 'השמירה נכשלה. השורות עד 400 תווים.' });
    } finally {
      this.savingOpening.set(false);
    }
  }

  private async loadOpening(): Promise<void> {
    try {
      this.fillOpening(await this.api.opening());
    } catch {
      // אפשר עדיין להציג את הפתיחה בלי קריינות
    }
  }

  private fillOpening(o: { audioUrl: string | null; title: string; lines: string | null }): void {
    this.audioUrl.set(o.audioUrl);
    this.title.set(o.title);
    this.lines.set(o.lines ?? '');
  }

  private async loadGreetings(): Promise<void> {
    try {
      this.greetings.set((await this.content.list<AdminGreeting>('greetings')).filter((g) => g.isActive));
    } catch {
      // בלי רשימה: הכפתור "ברכות" עדיין עובד
    }
  }

  protected async announce(): Promise<void> {
    if (!this.confirmWinner()) {
      this.confirmWinner.set(true);
      return;
    }
    this.confirmWinner.set(false);
    await this.run(() => this.api.announceWinner(), 'אין עדיין משפחה שסיימה את המשחק.');
  }

  private async refresh(): Promise<void> {
    try {
      this.state.set(await this.api.state());
    } catch {
      // ננסה שוב בעוד רגע
    }
  }

  private async run(action: () => Promise<ShowState>, noScores = 'הפעולה נכשלה.', noQuestions = 'הפעולה נכשלה.', disabled = 'הפעולה נכשלה.'): Promise<void> {
    this.busy.set(true);
    try {
      this.state.set(await action());
      this.message.set(null);
    } catch (e) {
      const body = e instanceof HttpErrorResponse ? e.error : null;
      const status = body?.status ?? null;
      if (body?.snapshot) this.state.set(body.snapshot as ShowState);
      const text =
        status === 'NoScores' ? noScores
        : status === 'NoQuestions' ? noQuestions
        : status === 'Disabled' ? disabled
        : status === 'NotPublished' ? 'הסטטיסטיקות יוצגו אחרי סיום המשחק (ניהול → דשבורד).'
        : 'הפעולה נכשלה.';
      this.message.set({ ok: false, text });
    } finally {
      this.busy.set(false);
    }
  }
}
