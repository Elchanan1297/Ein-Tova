import { NgOptimizedImage } from '@angular/common';
import { ChangeDetectionStrategy, Component, computed, inject } from '@angular/core';
import { RouterLink } from '@angular/router';
import { ConfigStore } from '../../core/config/config-store';
import { MusicStore } from '../../core/music/music-store';
import { Icon, IconName } from '../../shared/ui/icon/icon';

interface Tile {
  path: string;
  label: string;
  icon: IconName;
  /** לכל רוחב השורה */
  wide?: boolean;
}

/** מסך בית: לוגו, ברכת פתיחה ו־4 אריחי זכוכית. */
@Component({
  selector: 'app-home-page',
  imports: [RouterLink, NgOptimizedImage, Icon],
  templateUrl: './home-page.html',
  styleUrl: './home-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class HomePage {
  private readonly config = inject(ConfigStore);
  private readonly factsCount = this.config.factsLabelCount;
  private readonly music = inject(MusicStore);

  // סדר ברשת RTL: משחק | תוכנית / ברכות | תוצאות
  protected readonly tiles = computed<Tile[]>(() => [
    // הגמר המוזיקלי: בראש הרשימה כשהוא דלוק
    ...(this.music.state()?.enabled
      ? [{ path: '/music', label: this.music.active() ? 'הגמר המוזיקלי עכשיו!' : 'הגמר המוזיקלי', icon: 'music', wide: true } satisfies Tile]
      : []),
    { path: '/game', label: `משחק ${this.factsCount() ?? ''} עובדות`, icon: 'sparkles' },
    { path: '/program', label: 'תוכנית הערב', icon: 'calendar' },
    { path: '/greetings', label: 'ברכות', icon: 'play' },
    { path: '/leaderboard', label: 'משפחות ולוח תוצאות', icon: 'users' },
    // נקודות ומשימות (רק כשדלוק)
    ...(this.config.missionsEnabled()
      ? [{ path: '/missions', label: 'משימות ונקודות', icon: 'flag', wide: true } satisfies Tile]
      : this.config.pointsEnabled()
        ? [{ path: '/me', label: 'הנקודות שלי', icon: 'coin', wide: true } satisfies Tile]
        : []),
    // הפיד המשפחתי: מה שאישרנו לפרסם מהמשימות
    ...(this.config.missionsEnabled()
      ? [{ path: '/feed', label: 'מהמשפחה', icon: 'heart', wide: true } satisfies Tile]
      : []),
    // אחרי סיום המשחק
    ...(this.config.resultsPublished()
      ? [{ path: '/results', label: 'תוצאות וסטטיסטיקות', icon: 'trophy', wide: true } satisfies Tile]
      : []),
  ]);
}
