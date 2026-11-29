import { HttpClient, HttpHeaders } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { AppNotification, Mission, MissionDetail, MySubmission, SubmitResult, Txn, Wallet } from './points-models';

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
