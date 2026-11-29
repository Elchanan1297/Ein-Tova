import { Type, WritableSignal } from '@angular/core';
import { InputType, Mission, MissionConfig } from '../../../core/points/points-models';

/** מה שהמוזמן מילא. text נשמר כטיוטה מקומית; קובץ לא (גדול מדי ל־localStorage) */
export interface MissionDraft {
  text: string;
  file: Blob | null;
  /** כתובת זמנית לתצוגה מקדימה (URL.createObjectURL) */
  preview: string | null;
}

/** הקשר שכל רכיב קלט מקבל: המשימה, ההגדרות שלה, והטיוטה שהוא כותב אליה */
export interface MissionInputContext {
  mission: Mission;
  config: MissionConfig;
  draft: WritableSignal<MissionDraft>;
  /** קובץ שכבר נשלח (בתיקון: אפשר להשאיר אותו) */
  existingMediaUrl: string | null;
}

/** רכיב קלט: מקבל ctx. נרשם ב־MISSION_INPUTS לפי סוג הקלט, בלי שרשרת if */
export interface MissionInputComponent {
  ctx: () => MissionInputContext;
}

export type MissionInputRegistry = Partial<Record<InputType, Type<MissionInputComponent>>>;

/** הטיוטה מוכנה לשליחה (בדיקה בלקוח; השרת בודק שוב) */
export function draftReady(type: InputType, d: MissionDraft, hasExistingMedia: boolean, maxLength: number): boolean {
  switch (type) {
    case 'ShortText':
    case 'LongText':
      return d.text.trim().length > 0 && d.text.trim().length <= maxLength;
    case 'SongLink':
      return /^https?:\/\/\S+$/i.test(d.text.trim());
    case 'Choice':
      return d.text.length > 0;
    case 'Image':
    case 'Audio':
      return d.file !== null || hasExistingMedia;
    case 'SimpleConfirm':
      return true;
    default:
      return false;
  }
}
