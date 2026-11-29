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
}
