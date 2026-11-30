import { ChangeDetectionStrategy, Component } from '@angular/core';
import { RouterOutlet } from '@angular/router';
import { MuteButton } from '../mute-button/mute-button';
import { FlashBanner } from '../flash-banner/flash-banner';
import { MilestoneToast } from '../milestone-toast/milestone-toast';
import { MusicBanner } from '../music-banner/music-banner';
import { PointsChip } from '../points-chip/points-chip';
import { TabBar } from '../tab-bar/tab-bar';

/** מעטפת המסכים הפנימיים: רקע, עמודת תוכן, כפתור השתקה, מטבע והתראות (כשהנקודות דלוקות), פס הגמר המוזיקלי (כשהוא פעיל) וסרגל טאבים תחתון. */
@Component({
  selector: 'app-shell',
  imports: [RouterOutlet, TabBar, MuteButton, PointsChip, FlashBanner, MilestoneToast, MusicBanner],
  template: `
    <app-mute-button />
    <app-points-chip />
    <main class="page">
      <router-outlet />
    </main>
    <app-flash-banner />
    <app-music-banner />
    <app-milestone-toast />
    <app-tab-bar />
  `,
  styles: `
    :host { display: block; min-height: 100dvh; overflow-x: clip; background: var(--bg-app); }
    // עמודה בגובה המסך, כך שמסך (כמו המשחק) יכול להתמתח עד סרגל הטאבים
    main {
      display: flex;
      flex-direction: column;
      min-height: 100dvh;
      padding-block: 24px calc(110px + env(safe-area-inset-bottom));
    }
    /* פס משימת הבזק מעל סרגל הטאבים: עוד מקום בתחתית, כדי שלא יסתיר את סוף הדף */
    :host:has(app-flash-banner .flash) main { padding-bottom: calc(170px + env(safe-area-inset-bottom)); }
    /* פס הגמר המוזיקלי: אותו דבר, ומעל פס הבזק אם שניהם מוצגים */
    :host:has(app-music-banner .banner) main { padding-bottom: calc(170px + env(safe-area-inset-bottom)); }
    :host:has(app-flash-banner .flash):has(app-music-banner .banner) main { padding-bottom: calc(230px + env(safe-area-inset-bottom)); }
    :host:has(app-flash-banner .flash) app-music-banner { --mb-bottom: 156px; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class Shell {}
