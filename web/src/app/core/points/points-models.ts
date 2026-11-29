/** סוגי הקלט של משימה (מגיעים מהשרת; ההגדרה במסך הניהול) */
export type InputType = 'ShortText' | 'LongText' | 'Image' | 'Audio' | 'SongLink' | 'Choice' | 'SimpleConfirm' | 'AutoDetected';

/** המצב האישי של משימה (מחושב בשרת, fn_GuestMissionState) */
export type MissionState = 'Available' | 'Pending' | 'Revision' | 'Done' | 'Locked' | 'Closed' | 'Full' | 'Auto';

export type SubmissionStatus = 'PendingApproval' | 'Approved' | 'RequiresRevision' | 'Rejected' | 'Cancelled';

export interface Wallet {
  balance: number;
  reserved: number;
  totalEarned: number;
  /** נקודות שיתקבלו אם ההגשות שבבדיקה יאושרו */
  pendingPoints: number;
  completed: number;
  pendingCount: number;
  revisionCount: number;
  unread: number;
}

export interface Mission {
  missionId: number;
  title: string;
  description: string | null;
  icon: string | null;
  imageUrl: string | null;
  kind: 'Manual' | 'Auto';
  inputType: InputType;
  requiresApproval: boolean;
  opensAt: string | null;
  closesAt: string | null;
  maxPerParticipant: number;
  used: number;
  approved: number;
  points: number;
  multiplier: number;
  state: MissionState;
  lastSubmissionId: number | null;
  lastStatus: SubmissionStatus | null;
  configJson?: string | null;
  lastNote?: string | null;
}

export interface MissionConfig {
  choices?: string[];
  maxLength?: number;
}

export interface LastSubmission {
  submissionId: number;
  attempt: number;
  status: SubmissionStatus;
  payloadText: string | null;
  mediaKind: 'image' | 'audio' | null;
  reviewerNote: string | null;
  pointsAwarded: number | null;
  bonusPoints: number;
}

export interface MissionDetail {
  mission: Mission;
  last: LastSubmission | null;
  mediaUrl: string | null;
}

export interface Txn {
  txnId: number;
  type: string;
  amount: number;
  balanceAfter: number;
  description: string | null;
  createdAt: string;
}

export interface MySubmission {
  submissionId: number;
  missionId: number;
  title: string;
  inputType: InputType;
  status: SubmissionStatus;
  reviewerNote: string | null;
  attempt: number;
  points: number;
  awarded: number;
  createdAt: string;
  updatedAt: string;
}

export interface AppNotification {
  notificationId: number;
  type: string;
  title: string;
  body: string | null;
  link: string | null;
  readAt: string | null;
  createdAt: string;
}

export interface SubmitResult {
  status: string;
  duplicate?: boolean;
  submissionId?: number;
  submissionStatus?: SubmissionStatus;
  awarded?: number;
  message?: string;
}

/** טקסט רך למשתמש לכל סטטוס (משפחה, לא מערכת: אף אחד לא מקבל "נדחה") */
export const STATUS_TEXT: Record<SubmissionStatus, string> = {
  PendingApproval: 'בבדיקה',
  Approved: 'אושר, תודה!',
  RequiresRevision: 'נדרש תיקון קטן',
  Rejected: 'הפעם לא נוכל לצרף',
  Cancelled: 'בוטל',
};

/** הודעה בעברית לכל קוד שגיאה מהשרת */
export const SUBMIT_ERRORS: Record<string, string> = {
  Disabled: 'המשימות לא פעילות כרגע.',
  Paused: 'המשימות בהפסקה כרגע. נחזור בקרוב.',
  NotFound: 'המשימה לא נמצאה.',
  NotManual: 'את המשימה הזאת מקבלים אוטומטית.',
  NotOpen: 'המשימה עוד לא נפתחה.',
  Closed: 'המשימה כבר נסגרה.',
  HasOpen: 'כבר שלחת. ההגשה בבדיקה.',
  LimitReached: 'כבר השלמת את המשימה הזאת.',
  Full: 'המקומות במשימה הזאת נגמרו.',
  BadText: 'צריך לכתוב משהו (ולא ארוך מדי).',
  BadLink: 'הקישור לא תקין. הדביקו קישור שמתחיל ב־https://',
  BadChoice: 'בחרו אחת מהאפשרויות.',
  BadMedia: 'חסר קובץ.',
  NotRevision: 'אי אפשר לערוך את ההגשה הזאת.',
  TooBig: 'הקובץ גדול מדי.',
  BadType: 'סוג הקובץ לא נתמך.',
};

/** תיאור קצר לתנועה בהיסטוריה */
export const TXN_TEXT: Record<string, string> = {
  MissionReward: 'משימה',
  GameReward: 'המשחק',
  AdminBonus: 'בונוס',
  AdminAdjustment: 'תיקון',
  Reversal: 'ביטול',
  GiftSent: 'מתנה שנתת',
  GiftReceived: 'מתנה שקיבלת',
  RewardPurchase: 'תגמול',
  Refund: 'החזר',
};
