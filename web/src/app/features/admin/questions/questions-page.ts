import { CdkDrag, CdkDragDrop, CdkDragHandle, CdkDragPlaceholder, CdkDropList, moveItemInArray } from '@angular/cdk/drag-drop';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { Icon } from '../../../shared/ui/icon/icon';
import { MusicApi, MusicSettings } from '../data/music-api';
import { AdminQuestion, QuestionKind, QuestionsApi } from '../data/questions-api';
import { formatSec } from './ui/audio-clip';
import { QuestionEditor } from './ui/question-editor';
import { QuestionImport } from './ui/question-import';
import { mediaSrc } from '../../../shared/util/media-src';
import { EyeLoader } from '../../../shared/ui/eye-loader/eye-loader';

type Tab = 'game' | 'music';
const TAB_KEY = 'eintova.questionsTab';

/** תוצאת בדיקת קובץ שמע: אורך, או מה לא בסדר */
interface FileCheck {
  ok: boolean;
  text: string;
}

/** בודק שקובץ נטען בדפדפן ומחזיר את האורך שלו בשניות (null = לא נטען תוך 15 שניות) */
function probeAudio(url: string): Promise<number | null> {
  return new Promise((resolve) => {
    const a = new Audio();
    const done = (v: number | null) => {
      clearTimeout(timer);
      a.removeAttribute('src');
      a.load();
      resolve(v);
    };
    const timer = setTimeout(() => done(null), 15000);
    a.preload = 'metadata';
    a.onloadedmetadata = () => done(isFinite(a.duration) ? a.duration : null);
    a.onerror = () => done(null);
    a.src = mediaSrc(url);
  });
}

/**
 * השאלות בשני טאבים: המשחק הרגיל (גרירה, עריכה, השבתה/מחיקה, ייבוא),
 * והגמר המוזיקלי (הדלקה והגדרות, שאלות שמע, בדיקת קבצים). הסדר נשמר לכל טאב בנפרד.
 */
@Component({
  selector: 'app-questions-page',
  imports: [EyeLoader, CdkDropList, CdkDrag, CdkDragHandle, CdkDragPlaceholder, Icon, QuestionEditor, QuestionImport],
  templateUrl: './questions-page.html',
  styleUrl: './questions-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export default class QuestionsPage {
  private readonly api = inject(QuestionsApi);
  private readonly musicApi = inject(MusicApi);

  protected readonly tab = signal<Tab>(readTab());
  protected readonly kind = computed<QuestionKind>(() => (this.tab() === 'music' ? 'Audio' : 'Choice'));
  /** השאלות של הטאב הנוכחי, לפי הסדר */
  protected readonly visible = computed(() => this.questions()?.filter((q) => q.kind === this.kind()) ?? null);
  protected readonly musicCount = computed(() => this.questions()?.filter((q) => q.kind === 'Audio').length ?? 0);

  protected readonly music = signal<MusicSettings | null>(null);
  protected readonly musicDraft = signal<MusicSettings | null>(null);
  protected readonly musicSaving = signal(false);
  protected readonly musicDirty = computed(() => JSON.stringify(this.music()) !== JSON.stringify(this.musicDraft()));
  protected readonly checks = signal<Record<number, FileCheck>>({});
  protected readonly checking = signal(false);
  protected readonly fmt = formatSec;

  protected readonly questions = signal<AdminQuestion[] | null>(null);
  protected readonly loadFailed = signal(false);
  /** null = סגור, 'new' = שאלה חדשה, אחרת השאלה בעריכה */
  protected readonly editing = signal<AdminQuestion | 'new' | null>(null);
  protected readonly importing = signal(false);
  protected readonly confirmDelete = signal<number | null>(null);
  protected readonly notice = signal<{ ok: boolean; text: string } | null>(null);

  protected readonly activeCount = computed(() => this.visible()?.filter((q) => q.isActive).length ?? 0);

  constructor() {
    void this.load();
    void this.loadMusic();
  }

  protected setTab(t: Tab): void {
    this.tab.set(t);
    this.confirmDelete.set(null);
    try {
      localStorage.setItem(TAB_KEY, t);
    } catch {
      /* בלי אחסון: הטאב לא נזכר */
    }
  }

  protected async loadMusic(): Promise<void> {
    try {
      const s = await this.musicApi.settings();
      this.music.set(s);
      this.musicDraft.set({ ...s });
    } catch {
      /* בלי הגדרות: הכרטיס לא מוצג */
    }
  }

  protected patchMusic<K extends keyof MusicSettings>(k: K, v: MusicSettings[K]): void {
    this.musicDraft.update((d) => (d ? { ...d, [k]: v } : d));
  }

  protected async saveMusic(): Promise<void> {
    const d = this.musicDraft();
    if (!d) return;
    if (!(d.defaultMultiplier >= 1 && d.defaultMultiplier <= 10) || !(d.ivrExtraSec >= 0 && d.ivrExtraSec <= 120)) {
      this.say(false, 'מכפיל 1 עד 10, וזמן נוסף 0 עד 120 שניות.');
      return;
    }
    this.musicSaving.set(true);
    try {
      const s = await this.musicApi.saveSettings(d);
      this.music.set(s);
      this.musicDraft.set({ ...s });
      this.say(true, s.enabled ? 'הגמר המוזיקלי פעיל.' : 'ההגדרות נשמרו.');
    } catch {
      this.say(false, 'שמירת ההגדרות נכשלה.');
    } finally {
      this.musicSaving.set(false);
    }
  }

  /** טוען כל קובץ שמע בדפדפן (כמו במסך באולם) ובודק שהקטע לא חורג מאורך השיר */
  protected async checkFiles(): Promise<void> {
    const list = this.visible()?.filter((q) => q.audio) ?? [];
    this.checking.set(true);
    this.checks.set({});
    const results = await Promise.all(
      list.map(async (q) => {
        const a = q.audio!;
        const len = await probeAudio(a.audioUrl);
        let check: FileCheck;
        if (len == null) check = { ok: false, text: 'הקובץ לא נטען' };
        else if (a.clipStartSec + a.clipLenSec > len + 0.05) check = { ok: false, text: `הקטע חורג מהשיר (${formatSec(len)})` };
        else check = { ok: true, text: `תקין (${formatSec(len)})` };
        if (check.ok && a.revealLenSec != null && a.revealAudioUrl) {
          if ((await probeAudio(a.revealAudioUrl)) == null) check = { ok: false, text: 'הקובץ שאחרי החשיפה לא נטען' };
        }
        return [q.questionId, check] as const;
      }),
    );
    this.checks.set(Object.fromEntries(results));
    this.checking.set(false);
    const bad = results.filter(([, c]) => !c.ok).length;
    this.say(!bad, bad === 1 ? 'קובץ אחד צריך טיפול.' : bad ? `${bad} קבצים צריכים טיפול.` : 'כל הקבצים תקינים.');
  }

  protected async load(): Promise<void> {
    try {
      this.questions.set(await this.api.list());
      this.loadFailed.set(false);
    } catch {
      this.loadFailed.set(true);
    }
  }

  protected correctOf(q: AdminQuestion): string {
    return q.options.find((o) => o.isCorrect)?.body ?? '';
  }

  /** הגרירה משנה רק את הסדר בתוך הטאב (המשחק והגמר מסודרים כל אחד לחוד) */
  protected async drop(event: CdkDragDrop<AdminQuestion[]>): Promise<void> {
    const list = this.visible();
    if (!list || event.previousIndex === event.currentIndex) return;
    const next = [...list];
    moveItemInArray(next, event.previousIndex, event.currentIndex);
    const others = this.questions()?.filter((q) => q.kind !== this.kind()) ?? [];
    this.questions.set([...others, ...next]); // מיד על המסך, ושמירה ברקע
    try {
      await this.api.reorder(next.map((q) => q.questionId));
    } catch {
      this.say(false, 'שמירת הסדר נכשלה.');
      await this.load();
    }
  }

  protected async remove(q: AdminQuestion): Promise<void> {
    if (this.confirmDelete() !== q.questionId) {
      this.confirmDelete.set(q.questionId);
      return;
    }
    this.confirmDelete.set(null);
    try {
      await this.api.remove(q.questionId);
      this.questions.update((list) => list?.filter((x) => x.questionId !== q.questionId) ?? null);
      this.say(true, 'השאלה נמחקה.');
    } catch (e) {
      const inUse = e instanceof HttpErrorResponse && e.error?.status === 'InUse';
      this.say(false, inUse ? 'אי אפשר למחוק שאלה שכבר נענתה. אפשר להשבית אותה.' : 'המחיקה נכשלה.');
    }
  }

  /** השבתה/הפעלה מהירה מהרשימה */
  protected async toggleActive(q: AdminQuestion): Promise<void> {
    try {
      await this.api.save({ ...q, isActive: !q.isActive });
      this.questions.update((list) => list?.map((x) => (x.questionId === q.questionId ? { ...x, isActive: !x.isActive } : x)) ?? null);
    } catch {
      this.say(false, 'השמירה נכשלה.');
    }
  }

  protected async onSaved(): Promise<void> {
    this.editing.set(null);
    this.say(true, 'השאלה נשמרה.');
    await this.load();
  }

  protected async onImported(count: number): Promise<void> {
    this.importing.set(false);
    this.say(true, `יובאו ${count} שאלות.`);
    await this.load();
  }

  private say(ok: boolean, text: string): void {
    this.notice.set({ ok, text });
    setTimeout(() => this.notice.set(null), 3500);
  }
}

function readTab(): Tab {
  try {
    return localStorage.getItem(TAB_KEY) === 'music' ? 'music' : 'game';
  } catch {
    return 'game';
  }
}
