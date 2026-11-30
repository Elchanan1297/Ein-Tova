import { ImageField } from '../../ui/image-field';
import { ChangeDetectionStrategy, Component, ElementRef, afterNextRender, computed, inject, input, output, signal, viewChild } from '@angular/core';
import { HttpErrorResponse } from '@angular/common/http';
import { InputType } from '../../../../core/points/points-models';
import { EyeLoader } from '../../../../shared/ui/eye-loader/eye-loader';
import { Icon, IconName } from '../../../../shared/ui/icon/icon';
import { GlassSelect, SelectOption } from '../../../../shared/ui/select/glass-select';
import { AdminFamily, AdminGuest } from '../../data/guests-api';
import { AdminMission, MissionSave, PointsAdminApi } from '../../data/points-admin-api';

const INPUT_OPTIONS: SelectOption<InputType>[] = [
  { value: 'LongText', label: 'טקסט ארוך (ברכה)', icon: 'pencil' },
  { value: 'ShortText', label: 'טקסט קצר', icon: 'pencil' },
  { value: 'Image', label: 'תמונה', icon: 'image' },
  { value: 'Audio', label: 'הקלטה (עד דקה)', icon: 'mic' },
  { value: 'SongLink', label: 'קישור לשיר', icon: 'play' },
  { value: 'Choice', label: 'בחירה מרשימה', icon: 'check' },
  { value: 'SimpleConfirm', label: 'אישור פשוט ("סיימתי")', icon: 'check-circle' },
];

const ICONS: [IconName, string][] = [
  ['sparkles', 'ניצוץ'], ['heart', 'לב'], ['pencil', 'עט'], ['image', 'תמונה'], ['mic', 'מיקרופון'], ['play', 'נגינה'],
  ['gift', 'מתנה'], ['calendar', 'לוח שנה'], ['users', 'אנשים'], ['trophy', 'גביע'], ['flag', 'דגל'],
  ['check-circle', 'וי'], ['film', 'סרט'], ['question', 'שאלה'],
];

const FREE: InputType[] = ['ShortText', 'LongText', 'Image', 'Audio', 'SongLink'];

const FIELD_ERRORS: Record<string, string> = {
  title: 'כותרת חובה (עד 120 תווים).',
  description: 'התיאור ארוך מדי (עד 1000 תווים).',
  points: 'ניקוד: בין 0 ל־100,000.',
  inputType: 'סוג הקלט לא תקין.',
  autoEvent: 'בחרו אירוע למשימה אוטומטית.',
  opensAt: 'זמן הפתיחה לא תקין.',
  closesAt: 'זמן הסגירה חייב להיות אחרי זמן הפתיחה.',
  maxPerParticipant: 'מספר פעמים למשתתף: בין 1 ל־100.',
  maxTotal: 'מגבלה כוללת: 1 ומעלה, או ריק.',
  multiplier: 'מכפיל: עד 10.',
  choices: 'בבחירה צריך לפחות שתי אפשריות.',
  maxLength: 'אורך מקסימלי: בין 1 ל־2000.',
  guestIds: 'אחד המוזמנים שנבחרו לא קיים.',
  familyIds: 'אחת המשפחות שנבחרו לא קיימת.',
};

/** עורך משימה: הכול מהניהול, בלי קוד. תוכן חופשי תמיד עובר אישור (גם השרת אוכף) */
@Component({
  selector: 'app-mission-editor',
  imports: [EyeLoader, Icon, GlassSelect, ImageField],
  templateUrl: './mission-editor.html',
  styleUrls: ['../../points/ui/points-admin-common.scss', './mission-editor.scss'],
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MissionEditor {
  readonly mission = input<AdminMission | null>(null);
  readonly families = input<AdminFamily[]>([]);
  readonly guests = input<AdminGuest[]>([]);
  readonly saved = output<void>();
  readonly closed = output<void>();

  private readonly api = inject(PointsAdminApi);
  private readonly dialog = viewChild.required<ElementRef<HTMLDialogElement>>('dialog');

  protected readonly inputOptions = INPUT_OPTIONS;
  protected readonly kindOptions: SelectOption<'Manual' | 'Auto' | 'Flash'>[] = [
    { value: 'Manual', label: 'המשתתף שולח', icon: 'pencil' },
    { value: 'Flash', label: 'משימת בזק (עם ספירה לאחור)', icon: 'sparkles' },
    { value: 'Auto', label: 'אוטומטית מהמשחק', icon: 'gift' },
  ];
  protected readonly eventOptions: SelectOption<string>[] = [
    { value: 'CorrectAnswer', label: 'ענה נכון על שאלה' },
    { value: 'GameFinished', label: 'סיים את המשחק' },
    { value: 'GameStarted', label: 'התחיל לשחק' },
  ];
  protected readonly iconOptions: SelectOption<string>[] = ICONS.map(([value, label]) => ({ value, label, icon: value }));

  protected readonly title = signal('');
  protected readonly description = signal('');
  protected readonly icon = signal<string>('sparkles');
  protected readonly imageUrl = signal('');
  protected readonly points = signal(50);
  protected readonly kind = signal<'Manual' | 'Auto' | 'Flash'>('Manual');
  protected readonly inputType = signal<InputType>('LongText');
  protected readonly requiresApproval = signal(true);
  protected readonly autoEvent = signal('GameFinished');
  protected readonly opensAt = signal('');
  protected readonly closesAt = signal('');
  protected readonly maxPer = signal(1);
  protected readonly maxTotal = signal<string>('');
  protected readonly multiplier = signal(1);
  protected readonly sortOrder = signal(0);
  protected readonly isActive = signal(false);
  protected readonly isSecret = signal(false);
  protected readonly choices = signal('');
  protected readonly maxLength = signal<string>('');
  protected readonly familyIds = signal<number[]>([]);
  protected readonly guestIds = signal<number[]>([]);
  protected readonly audience = signal<'all' | 'some'>('all');
  protected readonly guestFilter = signal('');

  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);

  protected readonly free = computed(() => this.kind() !== 'Auto' && FREE.includes(this.inputType()));
  protected readonly effective = computed(() => Math.round(this.points() * this.multiplier()));
  protected readonly filteredGuests = computed(() => {
    const q = this.guestFilter().trim();
    const list = this.guests().filter((g) => g.isActive);
    return q ? list.filter((g) => g.fullName.includes(q)) : list.filter((g) => this.guestIds().includes(g.guestId));
  });

  constructor() {
    afterNextRender(() => {
      this.fill(this.mission());
      this.dialog().nativeElement.showModal();
    });
  }

  protected close(): void {
    this.dialog().nativeElement.close();
  }

  protected toggle(list: 'familyIds' | 'guestIds', id: number, on: boolean): void {
    this[list].update((ids) => (on ? [...new Set([...ids, id])] : ids.filter((x) => x !== id)));
  }

  protected async save(): Promise<void> {
    this.busy.set(true);
    this.error.set(null);
    const some = this.audience() === 'some';
    const config: MissionSave['config'] = {};
    if (this.inputType() === 'Choice') config.choices = this.choices().split('\n').map((c) => c.trim()).filter(Boolean);
    if (this.maxLength().trim()) config.maxLength = Number(this.maxLength());
    const body: MissionSave = {
      missionId: this.mission()?.missionId ?? null,
      title: this.title().trim(),
      description: this.description().trim() || null,
      icon: this.icon(),
      imageUrl: this.imageUrl() || null,
      points: Number(this.points()),
      kind: this.kind(),
      inputType: this.kind() === 'Auto' ? 'AutoDetected' : this.inputType(),
      requiresApproval: this.free() ? true : this.requiresApproval(),
      autoEvent: this.kind() === 'Auto' ? this.autoEvent() : null,
      opensAt: toIso(this.opensAt()),
      closesAt: toIso(this.closesAt()),
      maxPerParticipant: Number(this.maxPer()),
      maxTotal: this.maxTotal().trim() ? Number(this.maxTotal()) : null,
      multiplier: Number(this.multiplier()),
      sortOrder: Number(this.sortOrder()),
      isActive: this.isActive(),
      isSecret: this.isSecret(),
      config: Object.keys(config).length ? config : null,
      familyIds: some ? this.familyIds() : [],
      guestIds: some ? this.guestIds() : [],
    };
    try {
      await this.api.saveMission(body);
      this.saved.emit();
      this.close();
    } catch (e) {
      const field = e instanceof HttpErrorResponse ? (e.error?.field as string | undefined) : undefined;
      this.error.set((field && FIELD_ERRORS[field]) || 'השמירה נכשלה. בדקו את השדות ונסו שוב.');
    } finally {
      this.busy.set(false);
    }
  }

  private fill(m: AdminMission | null): void {
    if (!m) return;
    const cfg = parse(m.configJson);
    const assign = (parse(m.assignmentsJson) as { guestId?: number; familyId?: number }[] | null) ?? [];
    this.title.set(m.title);
    this.description.set(m.description ?? '');
    this.icon.set(m.icon ?? 'sparkles');
    this.imageUrl.set(m.imageUrl ?? '');
    this.points.set(m.points);
    this.kind.set(m.kind);
    this.inputType.set(m.kind === 'Auto' ? 'LongText' : m.inputType);
    this.requiresApproval.set(m.requiresApproval);
    this.autoEvent.set(m.autoEvent ?? 'GameFinished');
    this.opensAt.set(toLocal(m.opensAt));
    this.closesAt.set(toLocal(m.closesAt));
    this.maxPer.set(m.maxPerParticipant);
    this.maxTotal.set(m.maxTotal?.toString() ?? '');
    this.multiplier.set(m.multiplier);
    this.sortOrder.set(m.sortOrder);
    this.isActive.set(m.isActive);
    this.isSecret.set(m.isSecret);
    this.choices.set(((cfg?.['choices'] as string[] | undefined) ?? []).join('\n'));
    this.maxLength.set(cfg?.['maxLength']?.toString() ?? '');
    this.familyIds.set(assign.filter((a) => a.familyId).map((a) => a.familyId!));
    this.guestIds.set(assign.filter((a) => a.guestId).map((a) => a.guestId!));
    this.audience.set(assign.length ? 'some' : 'all');
  }
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
function parse(json: string | null): any {
  if (!json) return null;
  try {
    return JSON.parse(json);
  } catch {
    return null;
  }
}

/** datetime-local (זמן מקומי) → ISO UTC */
function toIso(local: string): string | null {
  if (!local) return null;
  const d = new Date(local);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
}

/** מהשרת (UTC בלי Z) → datetime-local */
function toLocal(utc: string | null): string {
  if (!utc) return '';
  const d = new Date(utc.endsWith('Z') ? utc : utc + 'Z');
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
}
