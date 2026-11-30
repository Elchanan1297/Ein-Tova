import { HttpClient, HttpHeaders } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import {
  AppNotification, GiftReceived, GiftRecipient, GiftSent, Goal, Mission, MissionDetail, MyRedemption, MySubmission, Reward,
  SubmitResult, Txn, Wallet, Auction, Raffle, FeedItem,
} from './points-models';

/** תוכן הגשה מהטופס. הקובץ כבר מוקטן בלקוח (תמונה) או מוקלט (שמע) */
export interface SubmissionPayload {
  text?: string | null;
  file?: Blob | null;
  kind?: 'image' | 'audio';
}

/** קריאות הנקודות והמשימות של המוזמן. כל הניקוד בשרת: הלקוח לא שולח סכומים */
@Injectable({ providedIn: 'root' })
export class PointsApi {
  private readonly http = inject(HttpClient);

  wallet(): Promise<Wallet> {
    return firstValueFrom(this.http.get<Wallet>('/api/me/wallet'));
  }

  transactions(before?: number): Promise<Txn[]> {
    const q = before ? `?before=${before}` : '';
    return firstValueFrom(this.http.get<Txn[]>(`/api/me/transactions${q}`));
  }

  submissions(): Promise<MySubmission[]> {
    return firstValueFrom(this.http.get<MySubmission[]>('/api/me/submissions'));
  }

  notifications(): Promise<{ items: AppNotification[]; unread: number }> {
    return firstValueFrom(this.http.get<{ items: AppNotification[]; unread: number }>('/api/me/notifications'));
  }

  markRead(upToId?: number): Promise<unknown> {
    return firstValueFrom(this.http.post('/api/me/notifications/read', { upToId: upToId ?? null }));
  }

  missions(): Promise<Mission[]> {
    return firstValueFrom(this.http.get<Mission[]>('/api/missions'));
  }

  mission(id: number): Promise<MissionDetail> {
    return firstValueFrom(this.http.get<MissionDetail>(`/api/missions/${id}`));
  }

  /** key: מפתח קבוע לטיוטה. ניסיון חוזר אחרי ניתוק עם אותו מפתח לא יוצר הגשה נוספת */
  submit(missionId: number, key: string, payload: SubmissionPayload): Promise<SubmitResult> {
    return firstValueFrom(
      this.http.post<SubmitResult>(`/api/missions/${missionId}/submissions`, form(payload), {
        headers: new HttpHeaders({ 'Idempotency-Key': key }),
      }),
    );
  }

  resubmit(submissionId: number, payload: SubmissionPayload): Promise<SubmitResult> {
    return firstValueFrom(this.http.put<SubmitResult>(`/api/submissions/${submissionId}`, form(payload)));
  }

  cancel(submissionId: number): Promise<SubmitResult> {
    return firstValueFrom(this.http.post<SubmitResult>(`/api/submissions/${submissionId}/cancel`, null));
  }

  // ---------- שלב ב׳ ----------
  rewards(): Promise<Reward[]> {
    return firstValueFrom(this.http.get<Reward[]>('/api/rewards'));
  }

  myRedemptions(): Promise<MyRedemption[]> {
    return firstValueFrom(this.http.get<MyRedemption[]>('/api/rewards/mine'));
  }

  /** key: מפתח קבוע לקנייה (לחיצה כפולה / ניסיון חוזר = קנייה אחת) */
  redeem(rewardId: number, key: string): Promise<{ status: string; redemptionStatus: string; price: number; revealText: string | null; revealImageUrl: string | null }> {
    return firstValueFrom(
      this.http.post<{ status: string; redemptionStatus: string; price: number; revealText: string | null; revealImageUrl: string | null }>(`/api/rewards/${rewardId}/redeem`, null, {
        headers: new HttpHeaders({ 'Idempotency-Key': key }),
      }),
    );
  }

  giftRecipients(): Promise<GiftRecipient[]> {
    return firstValueFrom(this.http.get<GiftRecipient[]>('/api/gifts/recipients'));
  }

  myGifts(): Promise<{ received: GiftReceived[]; sent: GiftSent[] }> {
    return firstValueFrom(this.http.get<{ received: GiftReceived[]; sent: GiftSent[] }>('/api/gifts/mine'));
  }

  sendGift(body: { toGuestId: number; amount: number; message: string | null; anonymous: boolean }, key: string): Promise<{ status: string; messageStatus: string }> {
    return firstValueFrom(
      this.http.post<{ status: string; messageStatus: string }>('/api/gifts', body, { headers: new HttpHeaders({ 'Idempotency-Key': key }) }),
    );
  }

  // ---------- שלב ג׳ ----------
  /** null = אין מכירה פתוחה (ולא נסגרה לאחרונה) */
  async auction(): Promise<Auction | null> {
    return (await firstValueFrom(this.http.get<Auction | null>('/api/auction'))) ?? null;
  }

  bid(auctionId: number, amount: number, key: string): Promise<{ status: string; endsAt: string }> {
    return firstValueFrom(
      this.http.post<{ status: string; endsAt: string }>(`/api/auction/${auctionId}/bid`, { amount }, { headers: new HttpHeaders({ 'Idempotency-Key': key }) }),
    );
  }

  raffles(): Promise<Raffle[]> {
    return firstValueFrom(this.http.get<Raffle[]>('/api/raffles'));
  }

  buyTickets(raffleId: number, count: number, key: string): Promise<{ status: string }> {
    return firstValueFrom(
      this.http.post<{ status: string }>(`/api/raffles/${raffleId}/tickets`, { count }, { headers: new HttpHeaders({ 'Idempotency-Key': key }) }),
    );
  }

  /** הפיד המשפחתי: רק מה שאושר ופורסם לפיד (השרת בודק) */
  feed(skip = 0): Promise<{ items: FeedItem[]; total: number }> {
    return firstValueFrom(this.http.get<{ items: FeedItem[]; total: number }>(`/api/feed?skip=${skip}&take=20`));
  }

  goal(): Promise<Goal> {
    return firstValueFrom(this.http.get<Goal>('/api/goal'));
  }
}

function form(p: SubmissionPayload): FormData {
  const f = new FormData();
  if (p.text) f.append('text', p.text);
  if (p.file) {
    f.append('kind', p.kind ?? 'image');
    f.append('file', p.file, p.kind === 'audio' ? 'recording' : 'image.jpg');
  }
  return f;
}
