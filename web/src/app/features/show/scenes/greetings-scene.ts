import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, input, signal, untracked } from '@angular/core';
import { canPlayVideo, youTubeId } from '../../../shared/util/youtube';
import { AdminGreeting } from '../../admin/data/content-api';
import { ShowVideo } from './show-video';

const SLIDE_MS = 9000;
/** אחרי שסרטון נגמר: רגע קטן לפני הברכה הבאה */
const AFTER_VIDEO_MS = 1500;

/**
 * ברכות במסך הגדול: מצגת שמתחלפת כל 9 שניות. ברכה מצולמת מתנגנת עד הסוף ורק אז עוברים.
 * מהשלט: בחירת ברכה מסוימת, עצירה והמשך, ומההתחלה.
 */
@Component({
  selector: 'app-greetings-scene',
  imports: [ShowVideo],
  template: `
    @if (current(); as g) {
      @for (k of [slideKey()]; track k) {
        <article class="slide rise" [class.text-only]="!image() && !playable()" [class.video]="playable()">
          @if (playing()) {
            <div class="media player"><app-show-video [url]="g.mediaUrl!" [paused]="paused()" (ended)="videoEnded()" (failed)="videoFailed()" /></div>
          } @else if (image(); as src) {
            <div class="media"><img class="backdrop" [src]="src" alt="" /><img class="photo" [src]="src" alt="" /></div>
          }
          <div class="words">
            @if (g.body) {
              <p class="body">״{{ g.body }}״</p>
            } @else if (g.kind === 'video') {
              <p class="body">ברכה מצולמת</p>
            }
            <p class="from"><strong>{{ g.senderName }}</strong> {{ g.relation }}</p>
          </div>
        </article>
      }
      <div class="dots" aria-hidden="true">
        @for (x of greetings(); track x.greetingId; let i = $index) {
          <span [class.on]="i === index()"></span>
        }
      </div>
    } @else {
      <p class="empty">הברכות יופיעו כאן</p>
    }
  `,
  styles: `
    :host { display: grid; grid-template-rows: 1fr auto; height: 100%; padding: 6vh 6vw 4vh; }
    .slide { display: grid; grid-template-columns: 1fr 1fr; align-items: center; gap: 5vw; min-height: 0; }
    .slide.text-only { grid-template-columns: 1fr; text-align: center; }
    /* סרטון: רוב המסך, השם בצד */
    .slide.video { grid-template-columns: 2.4fr 1fr; gap: 3vw; }
    .media.player { height: auto; aspect-ratio: 16 / 9; max-height: 80vh; background: #000; }
    /* התמונה תמיד שלמה; שאר המסגרת מתמלא בגרסה מטושטשת שלה */
    .media { position: relative; height: 78vh; border-radius: 4vh; overflow: hidden; box-shadow: 0 3vh 6vh rgba(0, 0, 0, 0.45); }
    .media img { position: absolute; inset: 0; width: 100%; height: 100%; }
    .media .photo { object-fit: contain; }
    .media .backdrop { object-fit: cover; filter: blur(4vh) brightness(0.55) saturate(1.25); transform: scale(1.2); }
    .words { display: grid; gap: 3vh; }
    .body { margin: 0; font: 700 5vh / 1.45 var(--font-display); color: var(--color-cream); }
    .text-only .body { font-size: 7vh; }
    .from { margin: 0; font-size: 3.4vh; color: rgba(248, 243, 234, 0.75); }
    .from strong { color: var(--color-gold); font-size: 4vh; }
    .dots { display: flex; justify-content: center; gap: 1vh; }
    .dots span { width: 1.2vh; height: 1.2vh; border-radius: 50%; background: rgba(255, 255, 255, 0.2); transition: background 0.4s; }
    .dots .on { background: var(--color-gold); }
    .empty { place-self: center; font-size: 4vh; color: rgba(248, 243, 234, 0.6); }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class GreetingsScene {
  readonly greetings = input.required<AdminGreeting[]>();
  /** "התחלת המצגת" נלחץ: אפשר לנגן עם קול */
  readonly active = input(false);
  readonly paused = input(false);
  /** ברכה שנבחרה בשלט, ומתי (selectCue === cue = הבחירה היא הפעולה האחרונה) */
  readonly selectedId = input<number | null>(null);
  readonly selectCue = input(0);
  /** עולה בכל "מההתחלה" או בחירה: הסרטון מתחיל מחדש */
  readonly cue = input(0);

  protected readonly index = signal(0);
  protected readonly slideKey = computed(() => `${this.index()}:${this.cue()}`);
  protected readonly playable = computed(() => {
    const g = this.current();
    return g?.kind === 'video' && canPlayVideo(g.mediaUrl);
  });
  /** סרטון שלא הצליח להתנגן: מציגים את התמונה שלו וממשיכים */
  private readonly broken = signal<string | null>(null);
  protected readonly playing = computed(() => this.playable() && this.active() && this.broken() !== this.slideKey());
  private timer: ReturnType<typeof setTimeout> | undefined;
  protected readonly current = computed(() => {
    const list = this.greetings();
    return list.length ? list[this.index() % list.length] : null;
  });
  protected readonly image = computed(() => {
    const g = this.current();
    if (g?.kind === 'image') return g.mediaUrl;
    const id = g?.kind === 'video' ? youTubeId(g.mediaUrl) : null;
    return id ? `https://i.ytimg.com/vi/${id}/maxresdefault.jpg` : null;
  });

  constructor() {
    // בחירה מהשלט: קופצים לברכה
    effect(() => {
      const cue = this.cue(), id = this.selectedId(), list = this.greetings();
      if (id === null || this.selectCue() !== cue) return;
      const i = list.findIndex((g) => g.greetingId === id);
      if (i >= 0) untracked(() => this.index.set(i));
    });
    // מעבר לבאה: תמונה/טקסט אחרי 9 שניות, סרטון כשנגמר. בעצירה הכל מחכה
    effect(() => {
      this.slideKey();
      const wait = this.paused() || this.playing();
      clearTimeout(this.timer);
      if (!wait) this.timer = setTimeout(() => this.next(), SLIDE_MS);
    });
    inject(DestroyRef).onDestroy(() => clearTimeout(this.timer));
  }

  protected videoEnded(): void {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.next(), AFTER_VIDEO_MS);
  }

  /** קישור שלא מתנגן: מציגים כמו תמונה וממשיכים כרגיל */
  protected videoFailed(): void {
    this.broken.set(this.slideKey());
  }

  private next(): void {
    const n = this.greetings().length;
    if (n > 1) this.index.update((i) => (i + 1) % n);
  }
}
