import { ChangeDetectionStrategy, Component, computed, inject } from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';
import { NavigationEnd, Router, RouterLink } from '@angular/router';
import { filter, map } from 'rxjs';
import { MusicStore } from '../../core/music/music-store';
import { Icon } from '../../shared/ui/icon/icon';

/**
 * הגמר המוזיקלי פעיל: פס מעל סרגל הטאבים בכל מסך (חוץ ממסך הגמר עצמו), שמוביל לענות.
 * כשיש גם משימת בזק, הפס עולה מעליה (--mb-bottom מהמעטפת).
 * כשהתשובות פתוחות ועוד לא עניתם, הפס בולט יותר.
 */
@Component({
  selector: 'app-music-banner',
  imports: [RouterLink, Icon],
  template: `
    @if (show()) {
      <a class="banner lg press" [class.gs]="urgent()" routerLink="/music" role="status">
        <span class="eq" aria-hidden="true"><i></i><i></i><i></i></span>
        <span class="t"><strong>הגמר המוזיקלי</strong> {{ text() }}</span>
        <app-icon name="arrow-left" />
      </a>
    }
  `,
  styles: `
    :host {
      position: fixed; z-index: 18; inset-inline: 12px; bottom: calc(var(--mb-bottom, 96px) + env(safe-area-inset-bottom));
      display: flex; justify-content: center; pointer-events: none;
    }
    .banner {
      display: flex; align-items: center; gap: 10px; width: min(100%, 540px); min-height: 52px; padding: 8px 16px; pointer-events: auto;
      border-radius: var(--radius-pill); text-decoration: none; animation: rise .5s cubic-bezier(.2,.8,.2,1) both;
      app-icon { width: 18px; height: 18px; flex: none; }
    }
    .t { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; strong { margin-inline-end: 6px; } }
    .eq { display: flex; align-items: end; gap: 3px; height: 18px; flex: none; }
    .eq i { width: 4px; height: 100%; border-radius: 2px; background: currentColor; transform-origin: bottom; animation: eq 1s ease-in-out infinite; }
    .eq i:nth-child(2) { animation-delay: -0.3s; }
    .eq i:nth-child(3) { animation-delay: -0.6s; }
    @keyframes eq { 0%, 100% { transform: scaleY(0.3); } 50% { transform: scaleY(1); } }
    @media (prefers-reduced-motion: reduce) { .banner, .eq i { animation: none; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MusicBanner {
  private readonly music = inject(MusicStore);
  private readonly router = inject(Router);
  private readonly url = toSignal(
    this.router.events.pipe(filter((e) => e instanceof NavigationEnd), map(() => this.router.url)),
    { initialValue: this.router.url },
  );

  protected readonly show = computed(() => this.music.active() && !this.url().startsWith('/music'));
  /** התשובות פתוחות ועוד לא עניתם */
  protected readonly urgent = computed(() => {
    const s = this.music.state();
    return s?.phase === 'Asking' && s.isOpen && s.myOptionId == null;
  });
  protected readonly text = computed(() => {
    const s = this.music.state();
    if (s?.phase === 'Intro') return 'מתחיל עכשיו';
    if (this.urgent()) return 'אפשר לענות!';
    if (s?.phase === 'Asking') return 'מנגינה באולם';
    return 'התשובה נחשפה';
  });
}
