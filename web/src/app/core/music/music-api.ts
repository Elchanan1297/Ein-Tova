import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';

export type MusicPhase = 'Idle' | 'Intro' | 'Asking' | 'Revealed';

/** המצב של המוזמן בגמר. זמנים מה־DB ב־UTC בלי Z. הנכונה והתוצאה האישית רק אחרי החשיפה */
export interface MusicState {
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
  holdMs: number | null;
  isOpen: boolean;
  correctOptionId: number | null;
  fact: string | null;
  myOptionId: number | null;
  myIsCorrect: boolean | null;
  myPoints: number | null;
  myMusicScore: number;
}

export interface MusicLiveResponse {
  state: MusicState;
  /** רק מרגע פתיחת התשובות, בסדר קבוע למוזמן */
  options: { optionId: number; body: string }[];
}

/** OK | AlreadyAnswered | NotOpen | Closed | NotActive | BadOption | Disabled | NoGuest */
export type AnswerStatus = string;

@Injectable({ providedIn: 'root' })
export class MusicApi {
  private readonly http = inject(HttpClient);

  live(): Promise<MusicLiveResponse> {
    return firstValueFrom(this.http.get<MusicLiveResponse>('/api/music/live', { headers: { 'ngsw-bypass': '1' } }));
  }

  answer(questionId: number, optionId: number): Promise<{ status: AnswerStatus }> {
    return firstValueFrom(this.http.post<{ status: AnswerStatus }>('/api/music/answer', { questionId, optionId }));
  }
}

/** זמן מה־DB (UTC בלי Z) → אלפיות שנייה */
export function utcMs(s: string | null | undefined): number {
  if (!s) return NaN;
  return Date.parse(/Z$|[+-]\d\d:\d\d$/.test(s) ? s : s + 'Z');
}
