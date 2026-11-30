import { ChangeDetectionStrategy, Component, DestroyRef, computed, inject, input, signal } from '@angular/core';
import { CountUp } from '../../../shared/ui/count-up/count-up';
import { ShowStage } from '../data/show-points';

/** המכירה הפומבית במסך הגדול: ההצעה המובילה, מי מוביל, ספירה לאחור, ובסוף הזוכה */
@Component({
  selector: 'app-auction-scene',
  imports: [CountUp],
  template: `
    @if (auction(); as a) {
      <div class="wrap">
        @if (a.imageUrl) { <img class="rise" [src]="a.imageUrl" alt="" /> }
        <div class="txt">
          <p class="kicker rise">מכירה פומבית</p>
          <h1 class="rise" style="--d: 0.08s">{{ a.title }}</h1>
          @if (a.status === 'Open') {
            <p class="price rise" style="--d: 0.15s"><app-count-up [value]="a.leaderBid ?? a.startPrice" /></p>
            <p class="who">{{ a.leaderName ? 'מוביל/ה: ' + a.leaderName : 'מחכים להצעה הראשונה' }}</p>
            <p class="clock" [class.hot]="left() <= 15" dir="ltr">{{ clock() }}</p>
          } @else {
            <p class="won rise">{{ a.winnerName ? a.winnerName + ' זכה/תה!' : 'נסגרה בלי הצעות' }}</p>
            @if (a.finalPrice) { <p class="who">ב־{{ a.finalPrice }} נקודות טובות</p> }
          }
        </div>
      </div>
    } @else {
      <p class="empty">אין מכירה פתוחה כרגע</p>
    }
  `,
  styles: `
    :host { display: grid; place-items: center; height: 100%; padding: 6vh 6vw; }
    .wrap { display: flex; align-items: center; gap: 5vw; }
    img { max-width: 40vw; max-height: 70vh; border-radius: 3vh; object-fit: cover; box-shadow: 0 2vh 6vh rgba(0, 0, 0, 0.45); }
    .txt { display: grid; justify-items: center; gap: 1.6vh; text-align: center; }
    .kicker { margin: 0; font-size: 3vh; letter-spacing: 0.14em; color: var(--color-gold); }
    h1 { margin: 0; font: 700 7vh / 1.1 var(--font-display); color: var(--color-cream); }
    .price { margin: 0; font: 900 18vh / 1 var(--font-display); color: var(--color-gold); }
    .who { margin: 0; font-size: 3.4vh; color: rgba(248, 243, 234, 0.85); }
    .clock { margin: 0; font-size: 6vh; font-weight: 700; font-variant-numeric: tabular-nums; &.hot { color: #f4a493; } }
    .won { margin: 0; font: 900 9vh / 1.1 var(--font-display); color: var(--color-gold); }
    .empty { font-size: 4vh; color: rgba(248, 243, 234, 0.7); }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class AuctionScene {
  readonly data = input<ShowStage | null>(null);
  protected readonly auction = computed(() => this.data()?.auction ?? null);
  private readonly now = signal(Date.now());
  protected readonly left = computed(() => {
    const a = this.auction();
    if (!a) return 0;
    const offset = Date.parse(a.serverNow + 'Z') - Date.now();
    return Math.max(0, Math.round((Date.parse(a.endsAt + 'Z') - (this.now() + offset)) / 1000));
  });
  protected readonly clock = computed(() => `${Math.floor(this.left() / 60)}:${String(this.left() % 60).padStart(2, '0')}`);

  constructor() {
    const t = setInterval(() => this.now.set(Date.now()), 500);
    inject(DestroyRef).onDestroy(() => clearInterval(t));
  }
}
