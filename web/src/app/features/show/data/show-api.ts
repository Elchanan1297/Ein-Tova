import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';

export type Scene = 'opening' | 'welcome' | 'leaderboard' | 'greetings' | 'winner' | 'quiz' | 'stats' | 'goal' | 'wall' | 'auction' | 'raffle' | 'slide' | 'music';

/** שלבים שאפשר להוסיף להם קריינות (לפתיחה יש הגדרה משלה) */
export type NarratableScene = 'welcome' | 'leaderboard' | 'greetings' | 'quiz' | 'winner' | 'stats' | 'goal' | 'wall' | 'auction' | 'raffle' | 'music';

/** סצנה שבוחרים בכפתור (זוכה ושקופית נבחרים בדרך משלהם) */
export type PlainScene = Exclude<Scene, 'winner' | 'slide'>;

/** קריינות לשלב, וכתובית שמופיעה על המסך בזמן הקריינות */
export interface ShowNarration {
  sceneKey: NarratableScene;
  audioUrl: string;
  caption: string | null;
}

/** שקופית משלכם: כותרת, טקסט, תמונה, קריינות, או סרטון (קליפ). עם סרטון: הקריינות קודם ואז הסרטון */
export interface ShowSlide {
  slideId: number;
  sortOrder: number;
  title: string;
  body: string | null;
  imageUrl: string | null;
  audioUrl: string | null;
  videoUrl: string | null;
  isActive: boolean;
}

export type ShowSlideDraft = Omit<ShowSlide, 'slideId' | 'sortOrder'> & { slideId: number | null };

export type MediaAction = 'play' | 'pause' | 'restart';

/** פתיחת האירוע: קובץ הקריינות, הכותרת, ושורות (מופרדות בשורה חדשה) */
export interface ShowOpening {
  audioUrl: string | null;
  title: string;
  lines: string | null;
}

export interface Winner {
  families: { name: string; displayScore: number; finished: number }[];
  rankBy: 'Total' | 'Average';
}

/** החידון על המסך. correct ו־fact מגיעים רק אחרי חשיפת התשובה */
export interface ShowQuiz {
  index: number;
  total: number;
  phase: 'question' | 'reveal' | 'done';
  auto: boolean;
  phaseAt: string;
  endsAt: string | null;
  nextAt: string | null;
  serverNow: string;
  question: {
    body: string;
    imageUrl: string | null;
    timeLimitSec: number;
    fact: string | null;
    options: { id: number; body: string; correct: boolean | null }[];
  } | null;
  stats: { answered: number; correct: number } | null;
}

export type MusicPhase = 'Idle' | 'Intro' | 'Asking' | 'Revealed';

/**
 * הגמר המוזיקלי במסך. הזמנים מה־DB ב־UTC בלי Z (לקרוא עם utcMs).
 * options רק מרגע פתיחת התשובות; correctOptionId, fact ו־stats רק אחרי החשיפה.
 */
export interface ShowMusic {
  enabled: boolean;
  phase: MusicPhase;
  seq: number;
  phaseAt: string;
  serverNow: string;
  questionId: number | null;
  position: number | null;
  questionCount: number;
  body: string | null;
  imageUrl: string | null;
  multiplier: number;
  isFinale: boolean;
  limitSec: number;
  opensAt: string | null;
  closesAt: string | null;
  revealAt: string | null;
  /** מושהה לפני הפתיחה: כמה נשאר עד שהתשובות נפתחות */
  holdMs: number | null;
  isOpen: boolean;
  answered: number;
  correctOptionId: number | null;
  fact: string | null;
  options: { optionId: number; body: string }[];
  stats: { answered: number; correct: number; picks: { optionId: number; picked: number }[] } | null;
}

/** שאלת גמר למסך ולשלט: השמע, הקטעים והתשובה הנכונה (רק למנהל) */
export interface MusicQuestion {
  questionId: number;
  position: number;
  body: string;
  imageUrl: string | null;
  fact: string | null;
  timeLimitSec: number;
  audioUrl: string;
  clipStartSec: number;
  clipLenSec: number;
  openAfterSec: number;
  multiplier: number;
  revealAudioUrl: string;
  revealStartSec: number;
  revealLenSec: number | null;
  isFinale: boolean;
  revealed: boolean;
  answered: number;
  options: { questionId: number; optionId: number; body: string; isCorrect: boolean }[];
}

export type MusicCommand = 'intro' | 'next' | 'pause' | 'resume' | 'replay' | 'reveal' | 'skip' | 'end';

/** זמן מה־DB (UTC בלי Z) או מ־.NET (עם Z) → אלפיות שנייה */
export function utcMs(s: string | null | undefined): number {
  if (!s) return NaN;
  return Date.parse(/[zZ]|[+-]\d\d:\d\d$/.test(s) ? s : s + 'Z');
}

export interface ShowState {
  scene: Scene;
  winner: Winner | null;
  changedAt: string;
  quiz: ShowQuiz | null;
  /** ברכה שנבחרה בשלט (null = מהראשונה) */
  greetingId: number | null;
  /** ה־cue של הבחירה האחרונה בשלט (שווה ל־cue = הבחירה היא הפעולה האחרונה) */
  greetingCue: number;
  /** הקריינות / הסרטון עצורים */
  paused: boolean;
  /** עולה בכל התחלה מחדש של הנגינה */
  cue: number;
  /** קיר התוכן: הגשה שנבחרה ("הצג עכשיו") וה־cue של הבחירה */
  wallItemId?: number | null;
  wallCue?: number;
  /** שקופית משלכם שמוצגת */
  slideId?: number | null;
  /** עולה בכל שינוי בשקופיות או בקריינות בניהול: המסך טוען מחדש */
  contentCue?: number;
  /** הגמר המוזיקלי (null = עוד לא נטען בשרת) */
  music?: ShowMusic | null;
}

/** שליטה במצגת (מנהל). המסך עצמו מקבל את השינויים ב־SignalR */
@Injectable({ providedIn: 'root' })
export class ShowApi {
  private readonly http = inject(HttpClient);

  state(): Promise<ShowState> {
    return firstValueFrom(this.http.get<ShowState>('/api/admin/show'));
  }

  setScene(scene: PlainScene): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/scene', { scene }));
  }

  /** החידון על המסך: start מתחיל מחדש, next/prev/reveal צעד אחד. 400 NoQuestions אם אין שאלות */
  quiz(action: 'start' | 'next' | 'prev' | 'reveal'): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>(`/api/admin/show/quiz/${action}`, null));
  }

  quizAuto(on: boolean): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/quiz/auto', { on }));
  }

  /** ברכה מסוימת על המסך; סרטון מתחיל לנגן */
  showGreeting(greetingId: number | null): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/greeting', { greetingId }));
  }

  /** הקריינות בפתיחה או הסרטון בברכות */
  media(action: MediaAction): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/media', { action }));
  }

  opening(): Promise<ShowOpening> {
    return firstValueFrom(this.http.get<ShowOpening>('/api/admin/show/opening'));
  }

  saveOpening(o: ShowOpening): Promise<ShowOpening> {
    return firstValueFrom(this.http.put<ShowOpening>('/api/admin/show/opening', o));
  }

  narrations(): Promise<ShowNarration[]> {
    return firstValueFrom(this.http.get<ShowNarration[]>('/api/admin/show/narrations'));
  }

  /** audioUrl ריק = הסרה. מחזיר את כל הקריינות אחרי השמירה */
  saveNarration(scene: NarratableScene, audioUrl: string | null, caption: string | null): Promise<ShowNarration[]> {
    return firstValueFrom(this.http.put<ShowNarration[]>(`/api/admin/show/narrations/${scene}`, { audioUrl: audioUrl ?? '', caption: caption ?? '' }));
  }

  slides(): Promise<ShowSlide[]> {
    return firstValueFrom(this.http.get<ShowSlide[]>('/api/admin/show/slides'));
  }

  saveSlide(slide: ShowSlideDraft): Promise<{ id: number }> {
    return firstValueFrom(this.http.post<{ id: number }>('/api/admin/show/slides', slide));
  }

  deleteSlide(id: number): Promise<unknown> {
    return firstValueFrom(this.http.delete(`/api/admin/show/slides/${id}`));
  }

  reorderSlides(ids: number[]): Promise<unknown> {
    return firstValueFrom(this.http.put('/api/admin/show/slides/order', ids));
  }

  /** שקופית על המסך (קריינות / סרטון מתחילים) */
  showSlide(slideId: number): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/slide', { slideId }));
  }

  /** הגמר המוזיקלי: השאלות המוכנות (עם השמע והתשובה הנכונה) */
  musicQuestions(): Promise<MusicQuestion[]> {
    return firstValueFrom(this.http.get<MusicQuestion[]>('/api/admin/show/music/questions'));
  }

  /** הגמר על המסך (עובר לסצנה ומחזיר את המצב). 400 עם status כשלא בוצע */
  music(command: MusicCommand | 'show'): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>(`/api/admin/show/music${command === 'show' ? '' : '/' + command}`, null));
  }

  musicAsk(questionId: number): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/music/ask', { questionId }));
  }

  /** מוחק את תשובות הגמר של השאלה (שאלה תקולה) */
  musicVoid(questionId: number): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/music/void', { questionId }));
  }

  /** מחשב את הזוכה עכשיו ומציג אותו. 400 NoScores אם עוד אף אחד לא סיים */
  announceWinner(): Promise<ShowState> {
    return firstValueFrom(this.http.post<ShowState>('/api/admin/show/winner', null));
  }
}
