import { ChangeDetectionStrategy, Component, computed, effect, input, signal, untracked } from '@angular/core';
import { canPlayVideo } from '../../../shared/util/youtube';
import { ShowSlide } from '../data/show-api';
import { SceneNarration } from './scene-narration';
import { ShowVideo } from './show-video';

/**
 * שקופית משלכם במסך הגדול: כותרת, טקסט ותמונה, עם קריינות (אם הועלתה).
 * עם סרטון (למשל קליפ של השיר): הקריינות קודם, ואז הסרטון על כל המסך. בסוף חוזרים לשקופית.
 * עצירה ו"מההתחלה" מהשלט (מההתחלה בונה את הסצנה מחדש).
 */
@Component({
  selector: 'app-slide-scene',
  imports: [ShowVideo, SceneNarration],
  template: `
    @if (slide(); as s) {
      @if (phase() === 'video') {
        <div class="video"><app-show-video [url]="s.videoUrl!" [paused]="paused()" (ended)="phase.set('end')" (failed)="phase.set('end')" /></div>
      } @else {
        <article class="card rise" [class.with-image]="!!s.imageUrl">
          @if (s.imageUrl; as src) {
            <div class="media"><img class="backdrop" [src]="src" alt="" /><img class="photo" [src]="src" alt="" /></div>
          }
          <div class="words">
            <h1>{{ s.title }}</h1>
            @if (s.body) {
              @for (p of paragraphs(); track $index) { <p>{{ p }}</p> }
            }
          </div>
        </article>
        @if (s.audioUrl && phase() === 'narration') {
          <app-scene-narration [url]="s.audioUrl" [active]="active()" [paused]="paused()" (done)="narrationDone()" />
        }
      }
    } @else {
      <p class="empty">השקופית לא נמצאה</p>
    }
  `,
  styles: `
    :host { position: absolute; inset: 0; display: grid; place-items: center; padding: 6vh 6vw; }
    .video { position: absolute; inset: 0; background: #000; }
    .card { display: grid; justify-items: center; gap: 5vh; width: 100%; text-align: center; }
    .card.with-image { grid-template-columns: 1fr 1fr; align-items: center; gap: 5vw; text-align: start; justify-items: stretch; }
    .media { position: relative; height: 78vh; border-radius: 4vh; overflow: hidden; box-shadow: 0 3vh 6vh rgba(0, 0, 0, 0.45); }
    .media img { position: absolute; inset: 0; width: 100%; height: 100%; }
    .media .photo { object-fit: contain; }
    .media .backdrop { object-fit: cover; filter: blur(4vh) brightness(0.55) saturate(1.25); transform: scale(1.2); }
    .words { display: grid; gap: 3vh; max-width: 70vw; }
    h1 {
      margin: 0;
      font: 900 10vh / 1.1 var(--font-display);
      text-wrap: balance;
      background: linear-gradient(180deg, #f2d698, var(--color-gold) 50%, var(--color-gold-deep));
      -webkit-background-clip: text; background-clip: text; color: transparent;
    }
    .with-image h1 { font-size: 8vh; }
    p { margin: 0; font-size: 4.4vh; font-weight: 600; line-height: 1.45; color: var(--color-cream); text-wrap: pretty; }
    .empty { font-size: 4vh; color: rgba(248, 243, 234, 0.6); }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class SlideScene {
  readonly slide = input.required<ShowSlide | null>();
  /** "התחלת המצגת" נלחץ: אפשר לנגן עם קול */
  readonly active = input.required<boolean>();
  readonly paused = input(false);

  /** narration = הקריינות (או השקופית לבד), video = הסרטון, end = אחרי הסרטון */
  protected readonly phase = signal<'narration' | 'video' | 'end'>('narration');
  private readonly hasVideo = computed(() => canPlayVideo(this.slide()?.videoUrl ?? null));
  protected readonly paragraphs = computed(() => (this.slide()?.body ?? '').split('\n').map((l) => l.trim()).filter(Boolean));

  constructor() {
    // בלי קריינות: הסרטון מתחיל מיד (אחרי "התחלת המצגת", כדי שיתנגן עם קול)
    effect(() => {
      const s = this.slide();
      if (s && !s.audioUrl && this.active()) untracked(() => this.narrationDone());
    });
  }

  protected narrationDone(): void {
    if (this.hasVideo() && this.phase() === 'narration') this.phase.set('video');
  }
}
