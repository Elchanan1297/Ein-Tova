import { ChangeDetectionStrategy, Component, DestroyRef, computed, effect, inject, input, signal, untracked } from '@angular/core';
import { ShowPoints } from '../data/show-points';

const SLIDE_MS = 12_000;

/**
 * קיר התוכן: ברכות ותמונות שאושרו ופורסמו למסך (הבדיקה בשרת). מתחלפות כל 12 שניות.
 * "הצג עכשיו" מהניהול קופץ להגשה שנבחרה.
 */
@Component({
  selector: 'app-wall-scene',
  template: `
    @if (item(); as it) {
      @for (k of [it.submissionId]; track k) {
        <article class="slide rise">
          @if (it.mediaUrl) { <img [src]="it.mediaUrl" alt="" /> }
          <div class="txt">
            <p class="mission">{{ it.missionTitle }}</p>
            @if (it.payloadText && it.inputType !== 'SongLink') { <p class="body">{{ it.payloadText }}</p> }
            <p class="who">{{ it.guestName }} · {{ it.familyName }}</p>
          </div>
        </article>
      }
    } @else {
      <p class="empty">ברכות מהמשפחה יופיעו כאן</p>
    }
  `,
  styles: `
    :host { display: grid; place-items: center; height: 100%; padding: 6vh 6vw; }
    .slide { display: flex; align-items: center; gap: 4vw; max-width: 88vw; }
    img { max-width: 46vw; max-height: 76vh; border-radius: 3vh; object-fit: contain; box-shadow: 0 2vh 6vh rgba(0, 0, 0, 0.45); }
    .txt { display: grid; gap: 2.4vh; min-width: 30vw; }
    .mission { margin: 0; font-size: 2.6vh; font-weight: 600; letter-spacing: 0.1em; color: var(--color-gold); }
    .body { margin: 0; font: 700 5vh / 1.4 var(--font-display); color: var(--color-cream); white-space: pre-line; overflow-wrap: anywhere; }
    .who { margin: 0; font-size: 3vh; color: rgba(248, 243, 234, 0.8); }
    .empty { font-size: 4vh; color: rgba(248, 243, 234, 0.7); }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class WallScene {
  readonly data = input<ShowPoints | null>(null);
  /** הגשה שנבחרה בניהול, וה־cue של הבחירה (כל בחירה חדשה קופצת אליה) */
  readonly selectedId = input<number | null>(null);
  readonly selectCue = input(0);

  private readonly index = signal(0);
  private readonly items = computed(() => this.data()?.wall ?? []);
  protected readonly item = computed(() => {
    const list = this.items();
    return list.length ? list[this.index() % list.length] : null;
  });

  constructor() {
    effect(() => {
      this.selectCue();
      const id = this.selectedId();
      untracked(() => {
        const i = id === null ? -1 : this.items().findIndex((w) => w.submissionId === id);
        this.index.set(i >= 0 ? i : 0);
      });
    });
    const timer = setInterval(() => this.index.update((i) => i + 1), SLIDE_MS);
    inject(DestroyRef).onDestroy(() => clearInterval(timer));
  }
}
