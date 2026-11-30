import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, effect, inject, signal, untracked } from '@angular/core';
import { PointsApi } from '../../core/points/points-api';
import { FeedItem } from '../../core/points/points-models';
import { PointsLive } from '../../core/points/points-live';
import { EyeLoader } from '../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../shared/ui/icon/icon';

/**
 * הפיד המשפחתי: ברכות, תמונות, הקלטות ושירים שהמשפחה שלחה במשימות, ושאישרנו לפרסם בפיד.
 * מתעדכן חי כשמשהו מתפרסם. תוכן פרטי או שלא אושר לא מגיע לכאן (הבדיקה בשרת).
 */
@Component({
  selector: 'app-feed-page',
  imports: [DatePipe, EyeLoader, Icon],
  template: `
    <header class="head rise">
      <h1>מהמשפחה</h1>
      <p>ברכות, תמונות ושירים לאבא, מכל המשפחה.</p>
    </header>

    @if (items() === null) {
      @if (failed()) {
        <p class="note" role="alert">לא הצלחנו לטעון. נסו שוב בעוד רגע.</p>
      } @else {
        <app-eye-loader [size]="48" label="טוען" />
      }
    } @else if (items()!.length === 0) {
      <p class="note">עוד אין כאן כלום. כשנאשר ברכות ותמונות מהמשפחה, הן יופיעו כאן.</p>
    } @else {
      <ul class="feed">
        @for (it of items(); track it.submissionId; let i = $index) {
          <li class="card lg rise" [style.--d.s]="i < 6 ? 0.05 * i : 0">
            @if (it.mediaUrl && it.mediaKind === 'image') {
              <img [src]="it.mediaUrl" alt="" loading="lazy" />
            }
            <div class="body">
              <p class="mission">{{ it.missionTitle }}</p>
              @if (it.payloadText) {
                @if (it.inputType === 'SongLink') {
                  <a class="link" [href]="it.payloadText" target="_blank" rel="noopener noreferrer"><app-icon name="play" /> לשיר</a>
                } @else {
                  <p class="text">{{ it.payloadText }}</p>
                }
              }
              @if (it.mediaUrl && it.mediaKind === 'audio') {
                <audio controls preload="none" [src]="it.mediaUrl"></audio>
              }
              <p class="who">{{ it.guestName }} · {{ it.familyName }} · <time>{{ it.publishedAt + 'Z' | date: 'd/M' }}</time></p>
            </div>
          </li>
        }
      </ul>
      @if (items()!.length < total()) {
        <button type="button" class="b lg press more" [disabled]="loadingMore()" (click)="more()">
          @if (loadingMore()) { <app-eye-loader [size]="22" label="טוען" /> } @else { עוד }
        </button>
      }
    }
  `,
  styles: `
    :host { display: grid; gap: 16px; padding-top: 40px; }
    .head h1 { font-family: var(--font-display); color: var(--color-gold); }
    .head p { margin: 6px 0 0; color: rgba(248, 243, 234, 0.78); }
    .feed { display: grid; gap: 14px; margin: 0; padding: 0; list-style: none; }
    .card { display: grid; gap: 0; overflow: hidden; border-radius: var(--radius-card); &::after { content: none; } }
    img { width: 100%; max-height: 70vh; object-fit: cover; display: block; }
    .body { display: grid; gap: 8px; padding: 14px 16px 16px; }
    .mission { margin: 0; font-size: 13px; letter-spacing: 0.06em; color: var(--color-gold); }
    .text { margin: 0; font-size: 18px; line-height: 1.6; white-space: pre-line; overflow-wrap: anywhere; }
    audio { width: 100%; }
    .link { display: inline-flex; align-items: center; gap: 6px; color: var(--color-gold); font-weight: 700; app-icon { width: 18px; height: 18px; } }
    .who { margin: 0; font-size: 14px; color: rgba(248, 243, 234, 0.65); }
    .more { justify-self: center; min-height: 48px; padding: 0 28px; border-radius: var(--radius-pill); font-weight: 700; &::after { content: none; } }
    .note { color: rgba(248, 243, 234, 0.75); }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class FeedPage {
  private readonly api = inject(PointsApi);
  private readonly live = inject(PointsLive);

  protected readonly items = signal<FeedItem[] | null>(null);
  protected readonly total = signal(0);
  protected readonly failed = signal(false);
  protected readonly loadingMore = signal(false);

  constructor() {
    effect(() => {
      this.live.feed();
      untracked(() => void this.load());
    });
  }

  protected async more(): Promise<void> {
    this.loadingMore.set(true);
    try {
      const r = await this.api.feed(this.items()?.length ?? 0);
      this.items.update((x) => [...(x ?? []), ...r.items.filter((i) => !x?.some((o) => o.submissionId === i.submissionId))]);
      this.total.set(r.total);
    } finally {
      this.loadingMore.set(false);
    }
  }

  /** טעינה מההתחלה (חדשים קודם). בעדכון חי נשמרים גם הפריטים שכבר נטענו בדפדוף */
  private async load(): Promise<void> {
    try {
      const r = await this.api.feed(0);
      const loaded = this.items()?.length ?? 0;
      if (loaded > r.items.length && loaded < r.total) {
        const rest = await this.api.feed(r.items.length);
        r.items.push(...rest.items);
      }
      this.items.set(r.items);
      this.total.set(r.total);
      this.failed.set(false);
    } catch {
      this.failed.set(this.items() === null);
    }
  }
}
