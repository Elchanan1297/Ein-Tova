import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, computed, effect, inject, output, signal } from '@angular/core';
import { Icon, IconName } from '../../../../shared/ui/icon/icon';
import { NarratableScene, ShowApi, ShowNarration } from '../../../show/data/show-api';
import { ContentApi, uploadError } from '../../data/content-api';
import { MediaSrcPipe } from '../../../../shared/util/media-src';

const STAGES: { scene: NarratableScene; label: string; icon: IconName }[] = [
  { scene: 'welcome', label: 'פתיחה', icon: 'home' },
  { scene: 'leaderboard', label: 'לוח תוצאות', icon: 'trophy' },
  { scene: 'greetings', label: 'ברכות', icon: 'play' },
  { scene: 'quiz', label: 'חידון', icon: 'question' },
  { scene: 'stats', label: 'סטטיסטיקות', icon: 'sparkles' },
  { scene: 'goal', label: 'יעד משפחתי', icon: 'coin' },
  { scene: 'wall', label: 'קיר ברכות', icon: 'heart' },
  { scene: 'auction', label: 'מכירה פומבית', icon: 'trophy' },
  { scene: 'raffle', label: 'הגרלה', icon: 'gift' },
  { scene: 'music', label: 'גמר מוזיקלי (מסך המעבר)', icon: 'music' },
  { scene: 'winner', label: 'הכרזת זוכה', icon: 'trophy' },
];

/** קריינות לכל שלב במצגת (לפתיחת האירוע יש כרטיס משלה): העלאה, החלפה, הסרה וכתובית */
@Component({
  selector: 'app-narrations-panel',
  imports: [Icon, MediaSrcPipe],
  template: `
    <section class="card lg">
      <h2>קריינות לשלבים</h2>
      <p>
        לכל שלב אפשר להעלות קריינות. היא מתנגנת פעם אחת כשעוברים לשלב, עם כתובית אם כתבתם.
        בברכות הסרטונים מתחילים אחרי הקריינות, ובהכרזת זוכה הקול של אבא בא אחריה.
      </p>
      <ul class="list">
        @for (st of stages; track st.scene) {
          @let n = byScene().get(st.scene);
          <li [class.has]="!!n">
            <div class="row">
              <app-icon [name]="st.icon" />
              <b>{{ st.label }}</b>
              @if (n) { <span class="tag">יש קריינות</span> }
              <span class="grow"></span>
              <label class="b lg press upload" [class.busy]="busy() === st.scene">
                <app-icon name="upload" />
                {{ busy() === st.scene ? 'מעלה…' : n ? 'החלפה' : 'העלאה' }}
                <input type="file" accept="audio/*,.mp3,.m4a,.aac,.ogg,.wav" [disabled]="!!busy()"
                  [attr.aria-label]="'קריינות ל' + st.label" (change)="pick(st.scene, $event)" />
              </label>
              @if (n) {
                <button type="button" class="b icon" [disabled]="!!busy()" [attr.aria-label]="'הסרת הקריינות של ' + st.label" (click)="remove(st.scene)">
                  <app-icon name="trash" />
                </button>
              }
            </div>
            @if (n) {
              <audio controls preload="none" [src]="n.audioUrl | mediaSrc"></audio>
              <label class="field">כתובית על המסך <small>לא חובה. נשמר כשיוצאים מהשדה</small>
                <input type="text" maxlength="400" [value]="n.caption ?? ''" placeholder="מה שהקריין אומר, בקצרה"
                  (change)="saveCaption(n, $any($event.target).value)" />
              </label>
            }
          </li>
        }
      </ul>
      <small class="sub">mp3, m4a, aac, ogg או wav, עד 25MB.</small>
      @if (message(); as m) {
        <p [class.error]="!m.ok" [class.ok]="m.ok" role="status">{{ m.text }}</p>
      }
    </section>
  `,
  styles: `
    :host { display: contents; }
    .card { display: grid; gap: 12px; padding: 16px 20px; border-radius: 20px; align-content: start; &::after { content: none; } }
    h2 { margin: 0; font-size: 20px; }
    p { margin: 0; color: rgba(248, 243, 234, 0.8); line-height: 1.5; }
    .list { display: grid; gap: 6px; margin: 0; padding: 0; list-style: none; }
    li { display: grid; gap: 8px; padding: 8px 10px; border: 1px solid transparent; border-radius: 14px; background: rgba(0, 0, 0, 0.18); }
    li.has { border-color: rgba(217, 182, 111, 0.35); }
    .row { display: flex; align-items: center; gap: 10px; min-height: 40px; > app-icon { flex: none; width: 20px; height: 20px; color: var(--color-gold); } }
    .grow { flex: 1; }
    .tag { padding: 2px 8px; border-radius: 99px; background: rgba(217, 182, 111, 0.18); color: var(--color-gold); font-size: 12px; font-weight: 700; }
    .upload {
      position: relative; display: flex; align-items: center; gap: 6px; padding: 7px 14px;
      border-radius: var(--radius-pill); font-weight: 700; font-size: 14px; cursor: pointer;
      &::after { content: none; }
      app-icon { width: 16px; height: 16px; }
      input { position: absolute; inset: 0; opacity: 0; cursor: pointer; }
      &.busy { opacity: 0.7; }
      &:focus-within { outline: 2px solid var(--color-gold); outline-offset: 2px; }
    }
    .icon {
      display: grid; place-items: center; width: 36px; height: 36px; border-radius: 50%; color: rgba(248, 243, 234, 0.7);
      app-icon { width: 18px; height: 18px; }
      &:hover { background: rgba(255, 255, 255, 0.08); color: var(--status-error, #f4a493); }
      &:disabled { opacity: 0.5; }
    }
    audio { width: 100%; height: 40px; }
    .field {
      display: grid; gap: 6px; font-weight: 600; font-size: 14px;
      small { font-weight: 400; color: rgba(248, 243, 234, 0.6); }
      input {
        width: 100%; padding: 9px 12px; border: 1px solid var(--glass-border); border-radius: 12px;
        background: rgba(255, 255, 255, 0.07); color: var(--color-cream); font: inherit; font-size: 16px; font-weight: 400;
      }
    }
    .sub { color: rgba(248, 243, 234, 0.6); font-size: 13px; }
    .error { color: var(--status-error, #f4a493); font-weight: 600; }
    .ok { color: var(--status-ok, #9fd8a4); font-weight: 600; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class NarrationsPanel {
  private readonly api = inject(ShowApi);
  private readonly content = inject(ContentApi);

  protected readonly stages = STAGES;
  private readonly narrations = signal<ShowNarration[]>([]);
  protected readonly byScene = computed(() => new Map(this.narrations().map((n) => [n.sceneKey, n])));
  /** השלב שמעלים לו עכשיו */
  protected readonly busy = signal<NarratableScene | null>(null);
  protected readonly message = signal<{ ok: boolean; text: string } | null>(null);
  /** השלבים שיש להם קריינות (השלט מציג להם עצירה / מההתחלה) */
  readonly narratedChange = output<ReadonlySet<string>>();

  constructor() {
    effect(() => this.narratedChange.emit(new Set(this.narrations().map((n) => n.sceneKey))));
    void this.api.narrations().then((n) => this.narrations.set(n)).catch(() => undefined);
  }

  protected async pick(scene: NarratableScene, e: Event): Promise<void> {
    const input = e.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.busy.set(scene);
    try {
      const url = await this.content.uploadAudio(file);
      await this.save(scene, url, this.byScene().get(scene)?.caption ?? null, 'הקריינות עלתה ונשמרה.');
    } catch (err) {
      this.message.set({ ok: false, text: uploadError(err instanceof HttpErrorResponse ? err.error?.status : undefined) });
    } finally {
      this.busy.set(null);
    }
  }

  protected async remove(scene: NarratableScene): Promise<void> {
    await this.save(scene, null, null, 'הקריינות הוסרה.');
  }

  protected async saveCaption(n: ShowNarration, caption: string): Promise<void> {
    await this.save(n.sceneKey, n.audioUrl, caption, 'הכתובית נשמרה.');
  }

  private async save(scene: NarratableScene, audioUrl: string | null, caption: string | null, okText: string): Promise<void> {
    try {
      this.narrations.set(await this.api.saveNarration(scene, audioUrl, caption));
      this.message.set({ ok: true, text: okText });
    } catch {
      this.message.set({ ok: false, text: 'השמירה נכשלה.' });
    }
  }
}
