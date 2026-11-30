import { ChangeDetectionStrategy, Component, DestroyRef, effect, inject, input, output, signal } from '@angular/core';
import { mediaSrc } from '../../../shared/util/media-src';

/**
 * קריינות של שלב במצגת (או של שקופית): מתנגנת פעם אחת כשנכנסים, נעצרת מהשלט,
 * ומציגה כתובית בתחתית המסך כל עוד היא מתנגנת. נבנית מחדש בכל "מההתחלה".
 */
@Component({
  selector: 'app-scene-narration',
  template: `
    @if (playing() && caption()) {
      <p class="caption" role="status">{{ caption() }}</p>
    }
  `,
  styles: `
    :host { position: absolute; inset-inline: 0; bottom: 9vh; z-index: 5; display: flex; justify-content: center; pointer-events: none; }
    .caption {
      max-width: min(80vw, 1400px);
      margin: 0;
      padding: 1.4vh 3vh;
      border-radius: 2vh;
      background: rgba(14, 16, 30, 0.72);
      color: var(--color-cream);
      font: 600 3.4vh / 1.45 var(--font-body);
      text-align: center;
      text-wrap: balance;
      animation: cap-in 0.6s ease both;
    }
    @keyframes cap-in { from { opacity: 0; transform: translateY(1.5vh); } }
    @media (prefers-reduced-motion: reduce) { .caption { animation: none; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class SceneNarration {
  readonly url = input.required<string>();
  readonly caption = input<string | null>(null);
  /** "התחלת המצגת" נלחץ (לפני זה הדפדפן לא ייתן לנגן) */
  readonly active = input.required<boolean>();
  readonly paused = input(false);
  /** הקריינות נגמרה (או לא הצליחה להתנגן) */
  readonly done = output<void>();

  protected readonly playing = signal(false);
  private readonly audio: HTMLAudioElement;
  private finished = false;

  constructor() {
    const a = new Audio();
    a.preload = 'auto';
    a.addEventListener('playing', () => this.playing.set(true));
    a.addEventListener('ended', () => this.finish());
    a.addEventListener('error', () => this.finish());
    this.audio = a;

    effect(() => {
      a.src = mediaSrc(this.url());
    });
    effect(() => {
      if (this.finished) return;
      // AbortError = עצירה מהשלט באמצע הטעינה, לא כישלון
      if (this.active() && !this.paused()) a.play().catch((e: unknown) => { if ((e as Error)?.name !== 'AbortError') this.finish(); });
      else a.pause();
    });

    inject(DestroyRef).onDestroy(() => {
      a.pause();
      a.removeAttribute('src');
    });
  }

  private finish(): void {
    if (this.finished) return;
    this.finished = true;
    this.playing.set(false);
    this.done.emit();
  }
}
