import { MissionState } from '../../core/points/points-models';
import { IconName } from '../../shared/ui/icon/icon';

/** תווית ואייקון לכל מצב של משימה, בטקסט רך */
export const STATE_UI: Record<MissionState, { label: string; icon: IconName }> = {
  Available: { label: 'מחכה לך', icon: 'sparkles' },
  Pending: { label: 'בבדיקה', icon: 'clock' },
  Revision: { label: 'נדרש תיקון קטן', icon: 'pencil' },
  Done: { label: 'הושלמה', icon: 'check-circle' },
  Locked: { label: 'נפתחת בקרוב', icon: 'lock' },
  Closed: { label: 'נסגרה', icon: 'lock' },
  Full: { label: 'המקומות נגמרו', icon: 'lock' },
  Auto: { label: 'מתקבלת אוטומטית', icon: 'gift' },
};
