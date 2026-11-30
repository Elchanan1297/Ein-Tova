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
  kind: 'Manual' | 'Auto' | 'Flash';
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
  AuctionWin: 'מכירה פומבית',
  RaffleTicket: 'כרטיסי הגרלה',
  RewardPurchase: 'תגמול',
  Refund: 'החזר',
};

// ---------- שלב ב׳ ----------
export type RewardState = 'Available' | 'Locked' | 'Closed' | 'SoldOut' | 'LimitReached';
export type RedemptionStatus = 'Pending' | 'Approved' | 'Delivered' | 'Rejected';

export interface Reward {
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
  /** תיבת הפתעה: התוכן נחשף בקנייה */
  isSurprise: boolean;
  mine: number;
  state: RewardState;
}

export interface MyRedemption {
  redemptionId: number;
  rewardId: number;
  name: string;
  price: number;
  status: RedemptionStatus;
  note: string | null;
  createdAt: string;
  /** תיבת הפתעה: מה יצא (אחרי אישור) */
  revealText: string | null;
  revealImageUrl: string | null;
}

export const REDEMPTION_TEXT: Record<RedemptionStatus, string> = {
  Pending: 'מחכה לאישור (הנקודות שמורות)',
  Approved: 'אושר, בדרך אליך',
  Delivered: 'נמסר',
  Rejected: 'הפעם לא, הנקודות חזרו',
};

export interface GiftRecipient {
  guestId: number;
  fullName: string;
  familyName: string;
}

export interface GiftReceived {
  transferId: number;
  amount: number;
  /** null = בעילום שם */
  fromName: string | null;
  /** רק אחרי אישור */
  message: string | null;
  messagePending: boolean;
  createdAt: string;
}

export interface GiftSent {
  transferId: number;
  amount: number;
  toName: string;
  message: string | null;
  messageStatus: 'None' | 'Pending' | 'Approved' | 'Hidden';
  isAnonymous: boolean;
  createdAt: string;
}

export interface Milestone {
  milestoneId: number;
  threshold: number;
  title: string;
  /** ההפתעה: מגיעה רק אחרי שהושגה */
  message: string | null;
  reachedAt: string | null;
}

export interface Goal {
  target: number;
  progress: number;
  milestones: Milestone[];
}

/** הודעות לקודי שגיאה של שלב ב׳ */
export const ACTION_ERRORS: Record<string, string> = {
  Disabled: 'זה לא פעיל כרגע.',
  Paused: 'הפעילות בהפסקה כרגע. נחזור בקרוב.',
  NotFound: 'לא נמצא.',
  NotOpen: 'עוד לא נפתח.',
  Closed: 'כבר נסגר.',
  SoldOut: 'נגמר המלאי.',
  LimitReached: 'כבר קיבלת את המקסימום מהתגמול הזה.',
  Insufficient: 'אין מספיק נקודות פנויות.',
  Self: 'אי אפשר לתת לעצמך.',
  BadAmount: 'הסכום לא בטווח המותר.',
  DailyLimit: 'הגעת למספר המתנות להיום. אפשר שוב מחר.',
  AnonymousOff: 'מתנה בעילום שם לא פעילה.',
};

// ---------- שלב ג׳ ----------
export interface Auction {
  auctionId: number;
  title: string;
  description: string | null;
  imageUrl: string | null;
  startPrice: number;
  step: number;
  status: 'Open' | 'Closed';
  endsAt: string;
  leaderBid: number | null;
  leaderName: string | null;
  winnerName: string | null;
  finalPrice: number | null;
  minNext: number;
  iAmLeader: boolean;
  iAmWinner: boolean;
  bids: number;
  /** שעון השרת (UTC), לספירה לאחור מדויקת */
  serverNow: string;
}

export interface Raffle {
  raffleId: number;
  title: string;
  description: string | null;
  imageUrl: string | null;
  ticketPrice: number;
  maxTicketsPerGuest: number;
  winnersCount: number;
  closesAt: string | null;
  status: 'Open' | 'Drawn';
  myTickets: number;
  totalTickets: number;
  canBuy: boolean;
  winnersJson: string | null;
  iWon: boolean;
}

Object.assign(ACTION_ERRORS, {
  NotOpen: 'זה עוד לא פתוח, או שכבר נסגר.',
  Ended: 'המכירה כבר נגמרה.',
  TooLow: 'מישהו הציע יותר. נסו סכום גבוה יותר.',
});

// ---------- הפיד המשפחתי ----------
export interface FeedItem {
  submissionId: number;
  guestName: string;
  familyName: string;
  missionTitle: string;
  inputType: InputType;
  payloadText: string | null;
  mediaKind: 'image' | 'audio' | null;
  /** כתובת חתומה לקובץ */
  mediaUrl: string | null;
  publishedAt: string;
}
