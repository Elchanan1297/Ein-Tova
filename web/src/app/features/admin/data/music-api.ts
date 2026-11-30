import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';

/** הגדרות הגמר המוזיקלי */
export interface MusicSettings {
  enabled: boolean;
  /** מכפיל לתשובה נכונה כשלא נקבע בשאלה (1 עד 10) */
  defaultMultiplier: number;
  /** שניות נוספות למענה מהטלפון הכשר */
  ivrExtraSec: number;
}

@Injectable({ providedIn: 'root' })
export class MusicApi {
  private readonly http = inject(HttpClient);

  settings(): Promise<MusicSettings> {
    return firstValueFrom(this.http.get<MusicSettings>('/api/admin/music/settings'));
  }

  saveSettings(s: MusicSettings): Promise<MusicSettings> {
    return firstValueFrom(this.http.put<MusicSettings>('/api/admin/music/settings', s));
  }
}
