import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';

/** נקודות במסך באולם (שלב ב׳): יעד, קיר התוכן שאושר ופורסם ל־Screen, ומשימות בזק פעילות */
export interface ShowPoints {
  goal: {
    enabled: boolean;
    target: number;
    progress: number;
    milestones: { milestoneId: number; threshold: number; title: string; message: string | null; reachedAt: string | null }[];
  };
  wall: {
    submissionId: number;
    guestName: string;
    familyName: string;
    missionTitle: string;
    inputType: string;
    payloadText: string | null;
    mediaKind: 'image' | null;
    mediaUrl: string | null;
  }[];
  flash: { missionId: number; title: string; points: number; multiplier: number; closesAt: string }[];
}

/** מכירה והגרלה במסך (שלב ג׳) */
export interface ShowStage {
  auction: {
    auctionId: number;
    title: string;
    imageUrl: string | null;
    startPrice: number;
    status: 'Open' | 'Closed';
    endsAt: string;
    leaderBid: number | null;
    leaderName: string | null;
    winnerName: string | null;
    finalPrice: number | null;
    bids: number;
    serverNow: string;
  } | null;
  raffle: {
    info: { raffleId: number; title: string; imageUrl: string | null; status: 'Open' | 'Drawn'; drawnAt: string | null; totalTickets: number };
    players: string[];
    winners: { position: number; fullName: string; familyName: string }[];
  } | null;
}

export interface MilestonePayload {
  title: string;
  threshold: number;
  message: string | null;
}

@Injectable({ providedIn: 'root' })
export class ShowPointsApi {
  private readonly http = inject(HttpClient);

  load(): Promise<ShowPoints> {
    return firstValueFrom(this.http.get<ShowPoints>('/api/admin/show/points'));
  }

  stage(): Promise<ShowStage> {
    return firstValueFrom(this.http.get<ShowStage>('/api/admin/show/stage'));
  }
}
