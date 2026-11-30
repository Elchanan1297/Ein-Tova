import { ChangeDetectionStrategy, Component, DestroyRef, computed, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { utcMs } from '../../core/music/music-api';
import { MusicStore } from '../../core/music/music-store';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../shared/ui/icon/icon';
import { TimerRing } from '../game/ui/timer-ring';

const LETTERS = ['א', 'ב', 'ג', 'ד', 'ה', 'ו'];
const INTRO_COUNTDOWN = 10;

/**
 * הגמר המוזיקלי בטלפון. בלי קול: המנגינה רק באולם.
 * מסך מעבר → "המנגינה מתנגנת באולם" → תשובות גדולות וטיימר (מהשרת) → "התשובה נשלחה" → נכון/לא נכון ונקודות.
 */
@Component({
  selector: 'app-music-page',
  imports: [Icon, TimerRing, EyeLoader, RouterLink],
  templateUrl: './music-page.html',
  styleUrl: './music-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class MusicPage {
  protected readonly music = inject(MusicStore);
  protected readonly letters = LETTERS;
  private readonly now = signal(Date.now());

  protected readonly s = this.music.state;
  protected readonly options = computed(() => this.music.live()?.options ?? []);
  private readonly serverNow = computed(() => this.now() + this.music.clockOffset());

  protected readonly introLeft = computed(() => {
    const at = utcMs(this.s()?.phaseAt);
    return isNaN(at) ? 0 : Math.max(0, INTRO_COUNTDOWN - Math.floor((this.serverNow() - at) / 1000));
  });
  protected readonly opensIn = computed(() => {
    const s = this.s();
    if (!s || s.phase !== 'Asking' || s.isOpen || s.holdMs != null) return null;
    return Math.max(0, Math.ceil((utcMs(s.opensAt) - this.serverNow()) / 1000));
  });
  protected readonly secondsLeft = computed(() => {
    const s = this.s();
    return s?.closesAt ? Math.max(0, Math.ceil((utcMs(s.closesAt) - this.serverNow()) / 1000)) : 0;
  });
  /** התשובה שלי (מהשרת, או מה שלחצתי ועוד בדרך) */
  protected readonly mine = computed(() => {
    const s = this.s();
    if (!s) return null;
    if (s.myOptionId != null) return s.myOptionId;
    const p = this.music.pending();
    return p && p.questionId === s.questionId ? p.optionId : null;
  });
  /** מה רואים עכשיו */
  protected readonly view = computed(() => {
    const s = this.s();
    if (!s) return 'loading';
    if (!s.enabled || s.phase === 'Idle') return 'idle';
    if (s.phase === 'Intro') return 'intro';
    if (s.phase === 'Revealed') return 'revealed';
    if (this.mine() != null) return 'sent';
    if (!s.isOpen) return 'listening';
    return this.secondsLeft() > 0 ? 'answer' : 'timeup';
  });
  protected readonly correctBody = computed(() => this.options().find((o) => o.optionId === this.s()?.correctOptionId)?.body ?? null);
  protected readonly myBody = computed(() => this.options().find((o) => o.optionId === this.mine())?.body ?? null);

  constructor() {
    const t = setInterval(() => this.now.set(Date.now()), 250);
    inject(DestroyRef).onDestroy(() => clearInterval(t));
    void this.music.refresh();
  }

  protected optionState(id: number): 'mine' | 'correct' | 'wrong' | '' {
    const s = this.s();
    if (s?.phase === 'Revealed') {
      if (id === s.correctOptionId) return 'correct';
      return id === this.mine() ? 'wrong' : '';
    }
    return id === this.mine() ? 'mine' : '';
  }
}
