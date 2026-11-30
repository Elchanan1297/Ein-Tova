import { Scene } from './data/show-api';

/** קיצור מקלדת במסך המצגת: המקש כפי שמוצג, ומה הוא עושה */
export interface KeyHint {
  key: string;
  label: string;
}

/** מעבר בין מסכים (עובד מכל מקום) */
export const SCENE_KEYS: KeyHint[] = [
  { key: '0', label: 'פתיחת האירוע' },
  { key: '1', label: 'פתיחה' },
  { key: '2', label: 'לוח תוצאות' },
  { key: '3', label: 'ברכות' },
  { key: '4', label: 'חידון' },
  { key: '5', label: 'סטטיסטיקות' },
  { key: '6', label: 'יעד משפחתי' },
  { key: '7', label: 'קיר ברכות' },
  { key: '8', label: 'מכירה פומבית' },
  { key: '9', label: 'הגרלה' },
  { key: 'M', label: 'גמר מוזיקלי' },
  { key: 'S', label: 'שקופית הבאה' },
  { key: 'W', label: 'הכרזת זוכה' },
];

export const GENERAL_KEYS: KeyHint[] = [
  { key: 'F', label: 'מסך מלא' },
  { key: 'H', label: 'הקיצורים' },
  { key: 'Esc', label: 'סגירת החלון' },
];

const MEDIA: KeyHint[] = [
  { key: 'רווח', label: 'עצירה / המשך' },
  { key: 'R', label: 'מההתחלה' },
];

/** המקשים של המסך הנוכחי (מוצגים בפס למטה ובראש חלון העזרה) */
export function sceneKeys(scene: Scene | undefined, opts: { musicPhase?: string; hasNarration: boolean }): { title: string; keys: KeyHint[] } | null {
  switch (scene) {
    case 'music': {
      // Enter תמיד עושה את הצעד הבא: מתחילים → חשיפה → השאלה הבאה
      const ph = opts.musicPhase ?? 'Idle';
      const keys: KeyHint[] = [{ key: 'Enter', label: musicNextLabel(ph) }];
      if (ph === 'Asking' || ph === 'Revealed') keys.push({ key: 'רווח', label: 'עצירה / המשך השיר' }, { key: 'R', label: 'השיר מההתחלה' });
      if (ph !== 'Intro') keys.push({ key: 'I', label: 'מסך המעבר' });
      keys.push({ key: 'E', label: 'סיום הגמר' });
      return { title: 'גמר מוזיקלי', keys };
    }
    case 'quiz':
      return {
        title: 'חידון',
        keys: [
          { key: 'Enter', label: 'חשיפת התשובה' },
          { key: '←', label: 'השאלה הבאה' },
          { key: '→', label: 'הקודמת' },
          { key: 'A', label: 'אוטומטי' },
        ],
      };
    case 'greetings':
      return { title: 'ברכות', keys: [{ key: '←', label: 'הברכה הבאה' }, { key: '→', label: 'הקודמת' }, ...MEDIA] };
    case 'slide':
      return { title: 'שקופית', keys: [{ key: 'S', label: 'הבאה' }, { key: 'Shift+S', label: 'הקודמת' }, ...MEDIA] };
    case 'opening':
      return { title: 'פתיחת האירוע', keys: MEDIA };
    default:
      return opts.hasNarration ? { title: 'קריינות', keys: MEDIA } : null;
  }
}

/** מה עושה "הצעד הבא" בגמר (Enter במסך, הכפתור הראשי בשלט) */
export function musicNextLabel(phase: string | undefined): string {
  switch (phase) {
    case 'Intro': return 'מתחילים: השאלה הראשונה';
    case 'Asking': return 'חשיפת התשובה';
    case 'Revealed': return 'השאלה הבאה';
    default: return 'השאלה הראשונה';
  }
}
