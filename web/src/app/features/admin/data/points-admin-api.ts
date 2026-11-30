import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { InputType, SubmissionStatus } from '../../../core/points/points-models';

export type Visibility = 'Private' | 'Family' | 'Screen' | 'Album';

export interface AdminMission {
  missionId: number;
  title: string;
  description: string | null;
  icon: string | null;
  imageUrl: string | null;
  points: number;
  kind: 'Manual' | 'Auto' | 'Flash';
  inputType: InputType;
  requiresApproval: boolean;
  autoEvent: 'GameStarted' | 'CorrectAnswer' | 'GameFinished' | null;
  opensAt: string | null;
  closesAt: string | null;
  maxPerParticipant: number;
  maxTotal: number | null;
  multiplier: number;
  sortOrder: number;
  isActive: boolean;
  isSecret: boolean;
  configJson: string | null;
  pending: number;
  approved: number;
  autoGranted: number;
  assignmentsJson: string | null;
}

/** מה שנשלח בשמירה (השרת מאמת הכול שוב) */
export interface MissionSave {
  missionId: number | null;
  title: string;
  description: string | null;
  icon: string | null;
  imageUrl?: string | null;
  points: number;
  kind: 'Manual' | 'Auto' | 'Flash';
  inputType: InputType;
  requiresApproval: boolean;
  autoEvent: string | null;
  opensAt: string | null;
  closesAt: string | null;
  maxPerParticipant: number;
  maxTotal: number | null;
  multiplier: number;
  sortOrder: number;
  isActive: boolean;
  isSecret: boolean;
  config: { choices?: string[]; maxLength?: number } | null;
  guestIds: number[];
  familyIds: number[];
}

export interface QueueItem {
  submissionId: number;
  missionId: number;
  missionTitle: string;
  inputType: InputType;
  points: number;
  guestId: number;
  guestName: string;
  familyName: string;
  isTest: boolean;
  attempt: number;
  status: SubmissionStatus;
  payloadText: string | null;
  mediaKind: 'image' | 'audio' | null;
  mediaUrl: string | null;
  reviewerNote: string | null;
  pointsAwarded: number | null;
  bonusPoints: number;
  visibility: Visibility;
  publishedAt: string | null;
  reviewedBy: string | null;
  reviewedAt: string | null;
  lockedBy: string | null;
  lockedUntil: string | null;
  rowVersion: string;
  createdAt: string;
  updatedAt: string;
}

export interface QueueResult {
  items: QueueItem[];
  counts: { status: SubmissionStatus; count: number }[];
}

export interface HistoryRow {
  reviewId: number;
  attempt: number;
  decision: string;
  note: string | null;
  adminName: string | null;
  snapshot: string | null;
  createdAt: string;
}

export interface WalletRow {
  guestId: number;
  fullName: string;
  familyName: string;
  familyId: number;
  isTest: boolean;
  isActive: boolean;
  balance: number;
  reserved: number;
  totalEarned: number;
  pending: number;
  lastActivity: string | null;
}

export interface AdminTxn {
  txnId: number;
  type: string;
  amount: number;
  balanceAfter: number;
  sourceType: string | null;
  sourceId: number | null;
  countsTowardGoal: boolean;
  description: string | null;
  adminName: string | null;
  reversalOfId: number | null;
  reversed: boolean;
  createdAt: string;
}

export interface PointsDashboard {
  summary: {
    guests: number;
    withPoints: number;
    granted: number;
    spent: number;
    goalPoints: number;
    inWallets: number;
    activeMissions: number;
    pending: number;
    revision: number;
    approved: number;
  };
  recent: { kind: 'Txn' | 'Submission'; at: string; guestName: string; text: string | null; amount: number | null; detail: string; isTest: boolean }[];
}

// ---------- שלב ב׳ ----------
export interface AdminReward {
  rewardId: number;
  name: string;
  description: string | null;
  imageUrl: string | null;
  price: number;
  stock: number | null;
  maxPerParticipant: number | null;
  availableFrom: string | null;
  availableTo: string | null;
  requiresApproval: boolean;
  isActive: boolean;
  isSecret: boolean;
  sortOrder: number;
  redeemed: number;
  pending: number;
  surpriseJson: string | null;
}

// ---------- שלב ג׳ ----------
export interface AdminAuction {
  auctionId: number;
  title: string;
  description: string | null;
  imageUrl: string | null;
  startPrice: number;
  step: number;
  durationSec: number;
  status: 'Draft' | 'Open' | 'Closed' | 'Cancelled';
  endsAt: string | null;
  leaderBid: number | null;
  leaderName: string | null;
  winnerName: string | null;
  finalPrice: number | null;
  bids: number;
}

export interface AdminRaffle {
  raffleId: number;
  title: string;
  description: string | null;
  imageUrl: string | null;
  ticketPrice: number;
  maxTicketsPerGuest: number;
  winnersCount: number;
  closesAt: string | null;
  status: 'Draft' | 'Open' | 'Drawn' | 'Cancelled';
  totalTickets: number;
  players: number;
  winnersJson: string | null;
}

export interface AdminRedemption {
  redemptionId: number;
  rewardId: number;
  rewardName: string;
  guestId: number;
  guestName: string;
  familyName: string;
  isTest: boolean;
  price: number;
  status: 'Pending' | 'Approved' | 'Delivered' | 'Rejected';
  note: string | null;
  adminName: string | null;
  createdAt: string;
}

export interface GiftMessage {
  transferId: number;
  amount: number;
  message: string;
  messageStatus: 'Pending' | 'Approved' | 'Hidden';
  isAnonymous: boolean;
  createdAt: string;
  fromName: string;
  toName: string;
  isTest: boolean;
}

export interface AdminGoal {
  enabled: boolean;
  target: number;
  progress: number;
  milestones: { milestoneId: number; threshold: number; title: string; message: string | null; reachedAt: string | null }[];
}

/** תשובת פעולה: Status מהפרוצדורה. שגיאה חוזרת כ־400 עם אותו מבנה */
export interface ActionResult {
  status: string;
  field?: string | null;
  missionId?: number;
  lockedBy?: string | null;
  lockedUntil?: string | null;
  amount?: number;
  /** אחרי נעילה: הגרסה החדשה של השורה (נשלחת בהחלטה) */
  rowVersion?: string | null;
}

@Injectable({ providedIn: 'root' })
export class PointsAdminApi {
  private readonly http = inject(HttpClient);

  // ---------- משימות ----------
  missions(): Promise<AdminMission[]> {
    return firstValueFrom(this.http.get<AdminMission[]>('/api/admin/missions'));
  }

  saveMission(m: MissionSave): Promise<ActionResult> {
    return firstValueFrom(
      m.missionId
        ? this.http.put<ActionResult>(`/api/admin/missions/${m.missionId}`, m)
        : this.http.post<ActionResult>('/api/admin/missions', m),
    );
  }

  duplicateMission(id: number): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/missions/${id}/duplicate`, null));
  }

  setMissionActive(id: number, value: boolean): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/missions/${id}/active`, { value }));
  }

  deleteMission(id: number): Promise<ActionResult> {
    return firstValueFrom(this.http.delete<ActionResult>(`/api/admin/missions/${id}`));
  }

  // ---------- אישורים ----------
  queue(f: { status?: string | null; missionId?: number | null; guestId?: number | null; inputType?: string | null; take?: number }): Promise<QueueResult> {
    let p = new HttpParams().set('take', f.take ?? 100);
    if (f.status) p = p.set('status', f.status);
    if (f.missionId) p = p.set('missionId', f.missionId);
    if (f.guestId) p = p.set('guestId', f.guestId);
    if (f.inputType) p = p.set('inputType', f.inputType);
    return firstValueFrom(this.http.get<QueueResult>('/api/admin/submissions', { params: p }));
  }

  history(id: number): Promise<HistoryRow[]> {
    return firstValueFrom(this.http.get<HistoryRow[]>(`/api/admin/submissions/${id}/history`));
  }

  lock(id: number): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/submissions/${id}/lock`, null));
  }

  unlock(id: number): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/submissions/${id}/unlock`, null));
  }

  decide(
    id: number,
    decision: 'approve' | 'revise' | 'reject',
    body: { note?: string | null; bonus?: number; visibility?: Visibility; rowVersion?: string },
  ): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/submissions/${id}/${decision}`, body));
  }

  bulkApprove(ids: number[], visibility: Visibility = 'Private'): Promise<{ submissionId: number; status: string }[]> {
    return firstValueFrom(
      this.http.post<{ submissionId: number; status: string }[]>('/api/admin/submissions/bulk-approve', { ids, visibility }),
    );
  }

  /** publishAt: ISO (UTC) לפרסום מתוזמן, או null = עכשיו */
  publish(id: number, visibility: Visibility, publishAt: string | null = null): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/submissions/${id}/publish`, { visibility, publishAt }));
  }

  // ---------- נקודות ----------
  dashboard(): Promise<PointsDashboard> {
    return firstValueFrom(this.http.get<PointsDashboard>('/api/admin/points/dashboard'));
  }

  wallets(): Promise<WalletRow[]> {
    return firstValueFrom(this.http.get<WalletRow[]>('/api/admin/points/wallets'));
  }

  guestTxns(guestId: number): Promise<AdminTxn[]> {
    return firstValueFrom(this.http.get<AdminTxn[]>(`/api/admin/points/${guestId}`));
  }

  /** key: מפתח קבוע לפעולה (לחיצה כפולה = תנועה אחת) */
  adjust(body: { guestId: number; kind: 'Bonus' | 'Adjust'; amount: number; reason: string; key: string }): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>('/api/admin/points/adjust', body));
  }

  reverse(txnId: number, reason: string): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>('/api/admin/points/reverse', { txnId, reason }));
  }

  setTest(guestId: number, value: boolean): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/guests/${guestId}/test`, { value }));
  }

  resetTest(): Promise<{ status: string; guests: number; submissions: number; transactions: number }> {
    return firstValueFrom(this.http.post<{ status: string; guests: number; submissions: number; transactions: number }>('/api/admin/points/reset-test', null));
  }

  /** מחיקת הגשה בכל סטטוס (גם אחרי פרסום). reversePoints: לבטל גם את הנקודות שקיבלה */
  deleteSubmission(id: number, reversePoints: boolean): Promise<{ status: string; reversed: number }> {
    return firstValueFrom(this.http.post<{ status: string; reversed: number }>(`/api/admin/submissions/${id}/delete`, { reversePoints }));
  }

  /** איפוס מלא של עולם הנקודות לכל המוזמנים. הקטלוג נשאר */
  resetAll(): Promise<{ status: string; wallets: number; submissions: number; transactions: number }> {
    return firstValueFrom(
      this.http.post<{ status: string; wallets: number; submissions: number; transactions: number }>('/api/admin/points/reset-all', { confirm: 'RESET' }),
    );
  }

  broadcast(title: string, body: string | null, link: string | null): Promise<{ status: string; sent: number }> {
    return firstValueFrom(this.http.post<{ status: string; sent: number }>('/api/admin/broadcast', { title, body, link }));
  }

  // ---------- שלב ב׳ ----------
  rewards(): Promise<AdminReward[]> {
    return firstValueFrom(this.http.get<AdminReward[]>('/api/admin/rewards'));
  }

  saveReward(r: Record<string, unknown>): Promise<ActionResult> {
    const id = r['rewardId'] as number | null;
    return firstValueFrom(id ? this.http.put<ActionResult>(`/api/admin/rewards/${id}`, r) : this.http.post<ActionResult>('/api/admin/rewards', r));
  }

  deleteReward(id: number): Promise<ActionResult> {
    return firstValueFrom(this.http.delete<ActionResult>(`/api/admin/rewards/${id}`));
  }

  redemptions(status?: string): Promise<{ items: AdminRedemption[]; counts: { status: string; count: number }[] }> {
    const q = status ? `?status=${status}` : '';
    return firstValueFrom(this.http.get<{ items: AdminRedemption[]; counts: { status: string; count: number }[] }>(`/api/admin/redemptions${q}`));
  }

  redemptionDecide(id: number, decision: 'approve' | 'reject' | 'deliver', note?: string | null): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/redemptions/${id}/${decision}`, { note: note ?? null }));
  }

  giftMessages(status = 'Pending'): Promise<{ items: GiftMessage[]; pending: number }> {
    return firstValueFrom(this.http.get<{ items: GiftMessage[]; pending: number }>(`/api/admin/gift-messages?status=${status}`));
  }

  giftMessageDecide(id: number, approve: boolean): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/gift-messages/${id}/${approve ? 'approve' : 'hide'}`, null));
  }

  goal(): Promise<AdminGoal> {
    return firstValueFrom(this.http.get<AdminGoal>('/api/admin/goal'));
  }

  saveGoal(body: { target: number; milestones: { threshold: number; title: string; message: string | null }[] }): Promise<ActionResult> {
    return firstValueFrom(this.http.put<ActionResult>('/api/admin/goal', body));
  }

  // ---------- שלב ג׳ ----------
  auctions(): Promise<AdminAuction[]> {
    return firstValueFrom(this.http.get<AdminAuction[]>('/api/admin/auctions'));
  }

  saveAuction(body: Record<string, unknown>): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>('/api/admin/auctions', body));
  }

  auctionAction(id: number, action: 'open' | 'close' | 'cancel'): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/auctions/${id}/${action}`, null));
  }

  raffles(): Promise<AdminRaffle[]> {
    return firstValueFrom(this.http.get<AdminRaffle[]>('/api/admin/raffles'));
  }

  saveRaffle(body: Record<string, unknown>): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>('/api/admin/raffles', body));
  }

  raffleAction(id: number, action: 'open' | 'cancel'): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/raffles/${id}/${action}`, null));
  }

  /** הגרלה בשרת, פעם אחת. אם כבר הוגרלה: alreadyDrawn והתוצאה הקיימת */
  drawRaffle(id: number): Promise<{ status: string; alreadyDrawn: boolean; winners: { position: number; fullName: string; familyName: string }[] }> {
    return firstValueFrom(this.http.post<{ status: string; alreadyDrawn: boolean; winners: { position: number; fullName: string; familyName: string }[] }>(`/api/admin/raffles/${id}/draw`, null));
  }

  /** ZIP של אלבום הברכות (index.html + קבצים) */
  albumZip(): Promise<Blob> {
    return firstValueFrom(this.http.get('/api/admin/album.zip', { responseType: 'blob' }));
  }

  launchFlash(missionId: number, minutes: number): Promise<ActionResult> {
    return firstValueFrom(this.http.post<ActionResult>(`/api/admin/missions/${missionId}/flash`, { minutes }));
  }

  /** "הצג עכשיו" במסך באולם */
  showOnScreen(submissionId: number): Promise<unknown> {
    return firstValueFrom(this.http.post('/api/admin/show/wall', { submissionId }));
  }

  settings(): Promise<Record<string, string | null>> {
    return firstValueFrom(this.http.get<Record<string, string | null>>('/api/admin/points/settings'));
  }

  saveSettings(values: Record<string, string | null>): Promise<ActionResult> {
    return firstValueFrom(this.http.put<ActionResult>('/api/admin/points/settings', values));
  }
}

/** טקסט בעברית לקודי שגיאה של פעולות ניהול */
export const ADMIN_ERRORS: Record<string, string> = {
  NotPending: 'הפריט כבר טופל.',
  LockedByOther: 'מנהל אחר עובד על הפריט הזה כרגע.',
  Conflict: 'הפריט השתנה בינתיים. טענו מחדש.',
  NoteRequired: 'כדי לבקש תיקון צריך לכתוב מה לתקן.',
  NotFound: 'לא נמצא.',
  ConfirmRequired: 'צריך אישור לפני איפוס.',
  NotApproved: 'אפשר לפרסם רק הגשה שאושרה.',
  Insufficient: 'אין מספיק נקודות פנויות. יתרה לא יכולה להיות שלילית.',
  ReasonRequired: 'חובה לכתוב סיבה.',
  AlreadyReversed: 'התנועה הזאת כבר בוטלה.',
  NotReversible: 'את התנועה הזאת אי אפשר לבטל.',
  Used: 'יש למשימה הגשות או נקודות. אפשר להשהות אותה במקום למחוק.',
  BadValue: 'אחד הערכים לא תקין.',
  BadState: 'הפריט כבר במצב אחר. טענו מחדש.',
  AnotherOpen: 'יש כבר מכירה פתוחה. קודם לסגור אותה.',
  NotDraft: 'אפשר לערוך או לפתוח רק טיוטה.',
  NotOpen: 'זה לא פתוח.',
};
