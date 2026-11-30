import { httpResource } from '@angular/common/http';
import { DOCUMENT, Injectable, computed, inject } from '@angular/core';

export interface PublicConfig {
  isOpen: boolean;
  gameMode: 'Always' | 'Window' | 'Closed';
  opensAt: string | null;
  closesAt: string | null;
  questionCount: number;
  factsLabelCount: number;
  secondsPerQuestion: number;
  voiceChance: number;
  /** המנהל סיים את המשחק: הדשבורדים גלויים לכולם */
  resultsPublished?: boolean;
  /** הגמר המוזיקלי דלוק (בניהול) */
  musicEnabled?: boolean;
  /** נקודות ומשימות. כבוי כברירת מחדל; כשכבוי אין ניווט ואין קריאות */
  points?: PointsFlags;
}

export interface PointsFlags {
  pointsEnabled: boolean;
  missionsEnabled: boolean;
  leaderboardEnabled: boolean;
  /** שם המטבע ("נקודות טובות") */
  currencyName: string;
  /** חלון מושהה (למשל שבת): אי אפשר להגיש */
  paused: boolean;
  // שלב ב׳
  rewardsEnabled?: boolean;
  giftsEnabled?: boolean;
  goalEnabled?: boolean;
  flashEnabled?: boolean;
  giftMin?: number;
  giftMax?: number;
  giftAllowAnonymous?: boolean;
  // שלב ג׳
  auctionsEnabled?: boolean;
  rafflesEnabled?: boolean;
}

/**
 * הגדרות ציבוריות של האירוע (`/api/config`). נטען בפתיחה, ושוב בכל חזרה לאפליקציה,
 * כדי ששינוי מהניהול (מספר בכותרת, פתיחת המשחק) יופיע בלי רענון ידני.
 */
@Injectable({ providedIn: 'root' })
export class ConfigStore {
  private readonly resource = httpResource<PublicConfig>(() => '/api/config');

  readonly config = computed(() => this.resource.value() ?? null);
  readonly factsLabelCount = computed(() => this.config()?.factsLabelCount ?? null);
  readonly resultsPublished = computed(() => this.config()?.resultsPublished === true);
  readonly musicEnabled = computed(() => this.config()?.musicEnabled === true);
  readonly pointsEnabled = computed(() => this.config()?.points?.pointsEnabled === true);
  readonly missionsEnabled = computed(() => this.config()?.points?.missionsEnabled === true);
  readonly currencyName = computed(() => this.config()?.points?.currencyName || 'נקודות טובות');
  readonly pointsPaused = computed(() => this.config()?.points?.paused === true);
  readonly rewardsEnabled = computed(() => this.config()?.points?.rewardsEnabled === true);
  readonly giftsEnabled = computed(() => this.config()?.points?.giftsEnabled === true);
  readonly goalEnabled = computed(() => this.config()?.points?.goalEnabled === true);
  readonly flashEnabled = computed(() => this.config()?.points?.flashEnabled === true);
  readonly auctionsEnabled = computed(() => this.config()?.points?.auctionsEnabled === true);
  readonly rafflesEnabled = computed(() => this.config()?.points?.rafflesEnabled === true);

  /** ההגדרות אחרי שנטענו (לשומרי ניווט). null אם הטעינה נכשלה */
  async ready(): Promise<PublicConfig | null> {
    for (let i = 0; i < 100 && this.resource.isLoading(); i++) await new Promise((r) => setTimeout(r, 50));
    return this.resource.hasValue() ? this.resource.value() : null;
  }

  constructor() {
    const document = inject(DOCUMENT);
    // שירות שחי לאורך כל האפליקציה: אין צורך להסיר את המאזין
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'visible') this.reload();
    });
  }

  reload(): void {
    this.resource.reload();
  }
}
