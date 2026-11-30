import { DestroyRef, Injectable, computed, inject, signal } from '@angular/core';
import { HubConnection, HubConnectionBuilder, HubConnectionState } from '@microsoft/signalr';
import { AdminSession } from '../../core/auth/admin-session';
import { AdminGreeting, AdminVoiceClip, ContentApi } from '../admin/data/content-api';
import { Leaderboard } from '../leaderboard/data/leaderboard-models';
import { MusicQuestion, ShowApi, ShowNarration, ShowOpening, ShowSlide, ShowState, utcMs } from './data/show-api';
import { MilestonePayload, ShowPoints, ShowPointsApi, ShowStage } from './data/show-points';

/**
 * מצב המסך הגדול: חיבור SignalR שמקבל את הסצנה ואת לוח התוצאות.
 * מסופק ברמת הדף; החיבור נסגר כשיוצאים.
 */
@Injectable()
export class ShowStore {
  private readonly content = inject(ContentApi);
  private readonly api = inject(ShowApi);

  readonly state = signal<ShowState | null>(null);
  readonly board = signal<Leaderboard | null>(null);
  readonly greetings = signal<AdminGreeting[]>([]);
  /** פתיחת האירוע (קריינות, כותרת, שורות). null = עוד נטען */
  readonly opening = signal<ShowOpening | null>(null);
  readonly connected = signal(false);
  readonly clockOffset = signal(0);
  readonly scene = computed(() => this.state()?.scene ?? 'welcome');
  /** נקודות (שלב ב׳): יעד, קיר, בזק. נטען בכל אירוע "points" מהשרת ובכל חיבור מחדש */
  readonly points = signal<ShowPoints | null>(null);
  /** אבן דרך שהושגה עכשיו: חגיגה מעל כל סצנה */
  readonly milestone = signal<MilestonePayload | null>(null);
  /** מכירה והגרלה (שלב ג׳) */
  readonly stage = signal<ShowStage | null>(null);
  /** עולה בכל הגרלה חדשה: סצנת ההגרלה מריצה את האנימציה פעם אחת */
  readonly drawCue = signal(0);
  private readonly pointsApi = inject(ShowPointsApi);
  /** קריינות לכל שלב (לפי שם הסצנה) ושקופיות משלכם. נטענים מחדש בכל שינוי בניהול (contentCue) */
  readonly narrations = signal<ReadonlyMap<string, ShowNarration>>(new Map());
  readonly slides = signal<ShowSlide[]>([]);
  readonly slide = computed(() => {
    const id = this.state()?.slideId;
    return id == null ? null : (this.slides().find((x) => x.slideId === id) ?? null);
  });

  /** שאלות הגמר המוזיקלי (עם השמע). נטענות כשנכנסים לגמר, וכששאלה שעוד לא אצלנו מופעלת */
  readonly musicQuestions = signal<MusicQuestion[]>([]);
  private musicLoading = false;

  private winnerClips: AdminVoiceClip[] = [];
  private destroyed = false;
  private readonly hub: HubConnection;

  constructor() {
    const session = inject(AdminSession);
    this.hub = new HubConnectionBuilder()
      .withUrl('/hubs/show', { accessTokenFactory: () => session.token() ?? '' })
      .withAutomaticReconnect({ nextRetryDelayInMilliseconds: () => 3000 }) // באולם: מנסים שוב לנצח
      .build();
    this.hub.on('state', (s: ShowState) => {
      // נכנסים לפתיחה: טוענים מחדש, אולי הועלתה קריינות חדשה
      if (s.scene === 'opening' && this.state()?.scene !== 'opening') void this.loadOpening();
      // נכנסים לברכות, או שנבחרה ברכה שעוד לא אצלנו: טוענים את הרשימה מחדש
      if (s.scene === 'greetings' && (this.state()?.scene !== 'greetings'
          || (s.greetingId !== null && !this.greetings().some((g) => g.greetingId === s.greetingId)))) {
        void this.loadContent();
      }
      // הפרש שעון השרת מהמחשב, כדי שהטיימר על המסך יתאים בדיוק לשרת
      if (s.quiz) this.clockOffset.set(Date.parse(s.quiz.serverNow) - Date.now() || 0);
      if (s.music && s.scene === 'music') {
        this.clockOffset.set(utcMs(s.music.serverNow) - Date.now() || 0);
        const id = s.music.questionId;
        // בכל כניסה לגמר ובכל שאלה חדשה: טוענים מחדש (אולי השיר או הקטע השתנו בניהול)
        const prevMusic = this.state()?.scene === 'music' ? this.state()?.music : null;
        if (!prevMusic || (id != null && (id !== prevMusic.questionId || !this.musicQuestions().some((q) => q.questionId === id)))) void this.loadMusic();
      }
      // שקופיות / קריינות השתנו בניהול, או שקופית שעוד לא אצלנו
      const prev = this.state();
      if ((prev && prev.contentCue !== s.contentCue)
          || (s.slideId != null && !this.slides().some((x) => x.slideId === s.slideId))) {
        void this.loadShowContent();
      }
      this.state.set(s);
    });
    this.hub.on('leaderboard', (b: Leaderboard) => this.board.set(b));
    this.hub.on('points', (e: { type: string; payload: MilestonePayload | null }) => {
      if (e.type === 'milestone' && e.payload) this.milestone.set(e.payload);
      if (e.type === 'auction' || e.type === 'raffle') {
        void this.loadStage().then(() => {
          if (e.type === 'raffle' && e.payload) this.drawCue.update((n) => n + 1);
        });
        return;
      }
      void this.loadPoints();
    });
    this.hub.onreconnecting(() => this.connected.set(false));
    this.hub.onreconnected(() => {
      this.connected.set(true);
      if (this.state()?.scene === 'music') void this.loadMusic();
      void this.loadShowContent();
      void this.loadPoints();
      void this.loadStage();
    });
    inject(DestroyRef).onDestroy(() => {
      this.destroyed = true;
      void this.hub.stop();
    });

    void this.connect();
    void this.loadContent();
    void this.loadShowContent();
    void this.loadPoints();
    void this.loadStage();
    // גיבוי: אם אירוע הוחמץ, הבזק שנגמר, הקיר והמכירה מתעדכנים בכל זאת
    const timer = setInterval(() => {
      void this.loadPoints();
      void this.loadStage();
    }, 30_000);
    inject(DestroyRef).onDestroy(() => clearInterval(timer));
  }

  /** קליפ אקראי לזוכה, אם יש */
  randomWinnerClip(): AdminVoiceClip | null {
    const clips = this.winnerClips;
    return clips.length ? clips[Math.floor(Math.random() * clips.length)] : null;
  }

  private async connect(): Promise<void> {
    while (!this.destroyed && this.hub.state === HubConnectionState.Disconnected) {
      try {
        await this.hub.start();
        this.connected.set(true);
      } catch {
        await new Promise((r) => setTimeout(r, 3000));
      }
    }
  }

  async loadMusic(): Promise<void> {
    if (this.musicLoading) return;
    this.musicLoading = true;
    try {
      this.musicQuestions.set(await this.api.musicQuestions());
    } catch {
      // ננסה שוב בשינוי הבא
    } finally {
      this.musicLoading = false;
    }
  }

  async loadPoints(): Promise<void> {
    try {
      this.points.set(await this.pointsApi.load());
    } catch {
      // בלי נתוני נקודות: הסצנות האלה מציגות טעינה
    }
  }

  async loadStage(): Promise<void> {
    try {
      this.stage.set(await this.pointsApi.stage());
    } catch {
      // בלי נתונים: הסצנות מציגות טעינה
    }
  }

  private async loadShowContent(): Promise<void> {
    try {
      const [narrations, slides] = await Promise.all([this.api.narrations(), this.api.slides()]);
      this.narrations.set(new Map(narrations.map((n) => [n.sceneKey, n])));
      this.slides.set(slides);
    } catch {
      // בלי קריינות ושקופיות שאר המצגת עובדת
    }
  }

  private async loadOpening(): Promise<void> {
    this.opening.set(null);
    try {
      this.opening.set(await this.api.opening());
    } catch {
      this.opening.set({ audioUrl: null, title: 'ברוכים הבאים', lines: null });
    }
  }

  private async loadContent(): Promise<void> {
    try {
      const [greetings, voices] = await Promise.all([
        this.content.list<AdminGreeting>('greetings'),
        this.content.list<AdminVoiceClip>('voices'),
      ]);
      this.greetings.set(greetings.filter((g) => g.isActive));
      this.winnerClips = voices.filter((v) => v.eventType === 'Winner' && v.isActive);
    } catch {
      // בלי ברכות/קליפים המצגת עדיין עובדת
    }
  }
}
