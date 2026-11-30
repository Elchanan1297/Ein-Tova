import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, inject, input, output, signal } from '@angular/core';
import { Icon } from '../../../../shared/ui/icon/icon';
import { canPlayVideo } from '../../../../shared/util/youtube';
import { ShowApi, ShowSlide, ShowSlideDraft, ShowState } from '../../../show/data/show-api';
import { ContentApi, uploadError } from '../../data/content-api';
import { MediaSrcPipe } from '../../../../shared/util/media-src';

const EMPTY: ShowSlideDraft = { slideId: null, title: '', body: null, imageUrl: null, audioUrl: null, videoUrl: null, isActive: true };

type UploadKind = 'image' | 'audio' | 'video';

/**
 * שקופיות משלכם במצגת: כותרת, טקסט, תמונה וקריינות, או סרטון (למשל קליפ של השיר).
 * עם סרטון: הקריינות (אם יש) קודם, ואז הסרטון על כל המסך.
 */
@Component({
  selector: 'app-slides-panel',
  imports: [Icon, MediaSrcPipe],
  template: `
    <section class="card lg">
      <div class="head">
        <h2>שקופיות וסרטונים</h2>
        @if (!draft()) {
          <button type="button" class="b lg gs press add" (click)="edit(null)"><app-icon name="plus" /> שקופית חדשה</button>
        }
      </div>
      <p>שקופית משלכם: כותרת, טקסט, תמונה וקריינות. אפשר גם סרטון, למשל הקליפ של השיר: הקריינות מתנגנת קודם ואז הסרטון על כל המסך.</p>

      @if (draft(); as d) {
        <form class="editor" (submit)="$event.preventDefault(); save()">
          <h3>{{ d.slideId ? 'עריכת שקופית' : 'שקופית חדשה' }}</h3>
          <label class="field">כותרת
            <input type="text" maxlength="150" required [value]="d.title" (input)="patch({ title: $any($event.target).value })" />
          </label>
          <label class="field">טקסט <small>לא חובה. כל שורה פסקה, עד 1000 תווים</small>
            <textarea rows="3" maxlength="1000" [value]="d.body ?? ''" (input)="patch({ body: $any($event.target).value })"></textarea>
          </label>

          <div class="files">
            <div class="file">
              <span class="f-label"><app-icon name="image" /> תמונה</span>
              @if (d.imageUrl; as src) {
                <img [src]="src" alt="" />
                <button type="button" class="b link" (click)="patch({ imageUrl: null })">הסרה</button>
              }
              <label class="b lg press upload">
                <app-icon name="upload" /> {{ uploading() === 'image' ? 'מעלה…' : d.imageUrl ? 'החלפה' : 'העלאה' }}
                <input type="file" accept="image/*" [disabled]="!!uploading()" (change)="pick('image', $event)" />
              </label>
            </div>

            <div class="file">
              <span class="f-label"><app-icon name="mic" /> קריינות</span>
              @if (d.audioUrl; as src) {
                <audio controls preload="none" [src]="src | mediaSrc"></audio>
                <button type="button" class="b link" (click)="patch({ audioUrl: null })">הסרה</button>
              }
              <label class="b lg press upload">
                <app-icon name="upload" /> {{ uploading() === 'audio' ? 'מעלה…' : d.audioUrl ? 'החלפה' : 'העלאה' }}
                <input type="file" accept="audio/*,.mp3,.m4a,.aac,.ogg,.wav" [disabled]="!!uploading()" (change)="pick('audio', $event)" />
              </label>
            </div>

            <div class="file">
              <span class="f-label"><app-icon name="film" /> סרטון</span>
              <label class="field">קישור <small>YouTube (לא רשום) או קישור ישיר ל־mp4</small>
                <input type="url" dir="ltr" maxlength="400" placeholder="https://" [value]="isUpload(d.videoUrl) ? '' : (d.videoUrl ?? '')"
                  (input)="patch({ videoUrl: $any($event.target).value })" />
              </label>
              @if (isUpload(d.videoUrl)) {
                <p class="uploaded"><app-icon name="check-circle" /> הועלה קובץ <button type="button" class="b link" (click)="patch({ videoUrl: null })">הסרה</button></p>
              }
              <label class="b lg press upload">
                <app-icon name="upload" />
                {{ uploading() === 'video' ? 'מעלה… ' + progress() + '%' : 'או העלאת קובץ' }}
                <input type="file" accept="video/mp4,video/webm,.mp4,.webm,.m4v" [disabled]="!!uploading()" (change)="pick('video', $event)" />
              </label>
              @if (uploading() === 'video') {
                <progress max="100" [value]="progress()"></progress>
              }
              <small class="sub">קובץ: mp4 או webm, עד 400MB. קובץ גדול עולה לאט, וקישור YouTube לא רשום חוסך את זה.</small>
              @if (d.videoUrl && !canPlay(d.videoUrl)) {
                <small class="warn">הקישור הזה לא יתנגן במסך. צריך קישור YouTube או קובץ mp4.</small>
              }
            </div>
          </div>

          <label class="check">
            <input type="checkbox" [checked]="d.isActive" (change)="patch({ isActive: $any($event.target).checked })" />
            פעילה (מופיעה בשלט)
          </label>

          <div class="actions">
            <button type="submit" class="b lg gs press" [disabled]="saving() || !!uploading()">שמירה</button>
            <button type="button" class="b lg press" [disabled]="saving()" (click)="draft.set(null)">ביטול</button>
          </div>
        </form>
      }

      @if (slides().length) {
        <ul class="list">
          @for (s of slides(); track s.slideId; let i = $index, last = $last) {
            <li [class.on]="currentId() === s.slideId" [class.off]="!s.isActive">
              <app-icon [name]="s.videoUrl ? 'film' : s.imageUrl ? 'image' : 'sparkles'" />
              <span class="who">
                <b>{{ s.title }}</b>
                <small>{{ describe(s) }}</small>
              </span>
              <span class="order">
                <button type="button" class="b icon up" [disabled]="i === 0 || saving()" aria-label="למעלה" (click)="move(i, -1)"><app-icon name="chevron-down" /></button>
                <button type="button" class="b icon" [disabled]="last || saving()" aria-label="למטה" (click)="move(i, 1)"><app-icon name="chevron-down" /></button>
              </span>
              <button type="button" class="b icon" [attr.aria-label]="'עריכה: ' + s.title" (click)="edit(s)"><app-icon name="pencil" /></button>
              <button type="button" class="b icon del" [attr.aria-label]="confirmDelete() === s.slideId ? 'בטוח? לחצו שוב למחיקה' : 'מחיקה: ' + s.title"
                [class.confirm]="confirmDelete() === s.slideId" (click)="remove(s)"><app-icon name="trash" /></button>
              <button type="button" class="b lg press show" [disabled]="busy() || !s.isActive" (click)="show(s)">
                <app-icon name="play" /> הצגה
              </button>
            </li>
          }
        </ul>
      } @else if (!draft()) {
        <p class="sub">עוד אין שקופיות.</p>
      }

      @if (message(); as m) {
        <p [class.error]="!m.ok" [class.ok]="m.ok" role="status">{{ m.text }}</p>
      }
    </section>
  `,
  styles: `
    :host { display: contents; }
    .card { display: grid; gap: 12px; padding: 16px 20px; border-radius: 20px; align-content: start; &::after { content: none; } }
    .head { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 10px; }
    h2 { margin: 0; font-size: 20px; }
    h3 { margin: 0; font-size: 17px; color: var(--color-gold); }
    p { margin: 0; color: rgba(248, 243, 234, 0.8); line-height: 1.5; }
    .add, .actions button, .show {
      display: flex; align-items: center; gap: 6px; padding: 9px 16px; border-radius: var(--radius-pill); font-weight: 700;
      &::after { content: none; }
      app-icon { width: 18px; height: 18px; }
      &:disabled { opacity: 0.55; }
    }
    .editor { display: grid; gap: 12px; padding: 14px; border: 1px solid rgba(217, 182, 111, 0.35); border-radius: 16px; background: rgba(0, 0, 0, 0.18); }
    .field {
      display: grid; gap: 6px; font-weight: 600; font-size: 14px;
      small { font-weight: 400; color: rgba(248, 243, 234, 0.6); }
      input, textarea {
        width: 100%; padding: 9px 12px; border: 1px solid var(--glass-border); border-radius: 12px;
        background: rgba(255, 255, 255, 0.07); color: var(--color-cream); font: inherit; font-size: 16px; font-weight: 400; resize: vertical;
      }
    }
    .files { display: grid; gap: 10px; grid-template-columns: repeat(auto-fit, minmax(240px, 1fr)); }
    .file { display: grid; gap: 8px; align-content: start; padding: 10px 12px; border-radius: 14px; background: rgba(255, 255, 255, 0.04); }
    .f-label { display: flex; align-items: center; gap: 6px; font-weight: 700; app-icon { width: 18px; height: 18px; color: var(--color-gold); } }
    .file img { width: 100%; max-height: 140px; object-fit: contain; border-radius: 10px; background: rgba(0, 0, 0, 0.3); }
    .file audio { width: 100%; height: 40px; }
    .file progress { width: 100%; accent-color: var(--color-gold); }
    .uploaded { display: flex; align-items: center; gap: 6px; font-size: 14px; app-icon { width: 16px; height: 16px; color: var(--status-ok, #9fd8a4); } }
    .upload {
      position: relative; justify-self: start; display: flex; align-items: center; gap: 6px; padding: 7px 14px;
      border-radius: var(--radius-pill); font-weight: 700; font-size: 14px; cursor: pointer;
      &::after { content: none; }
      app-icon { width: 16px; height: 16px; }
      input { position: absolute; inset: 0; opacity: 0; cursor: pointer; }
      &:focus-within { outline: 2px solid var(--color-gold); outline-offset: 2px; }
    }
    .link { justify-self: start; color: rgba(248, 243, 234, 0.7); text-decoration: underline; font-size: 14px; }
    .check { display: flex; align-items: center; gap: 8px; font-weight: 600; input { width: 18px; height: 18px; accent-color: var(--color-gold); } }
    .actions { display: flex; flex-wrap: wrap; gap: 8px; }
    .list { display: grid; gap: 6px; margin: 0; padding: 0; list-style: none; }
    li {
      display: flex; align-items: center; gap: 6px; padding: 8px 10px; border: 1px solid transparent; border-radius: 14px; background: rgba(0, 0, 0, 0.18);
      > app-icon { flex: none; width: 20px; height: 20px; color: var(--color-gold); }
      &.on { border-color: var(--color-gold); }
      &.off { opacity: 0.6; }
    }
    .who { display: grid; flex: 1; min-width: 0; padding-inline-start: 4px; }
    .who b, .who small { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .who small { color: rgba(248, 243, 234, 0.6); font-size: 12px; }
    .order { display: flex; }
    .icon {
      display: grid; place-items: center; flex: none; width: 34px; height: 34px; border-radius: 50%; color: rgba(248, 243, 234, 0.75);
      app-icon { width: 17px; height: 17px; }
      &:hover { background: rgba(255, 255, 255, 0.08); color: var(--color-cream); }
      &:disabled { opacity: 0.35; }
      &.up app-icon { rotate: 180deg; }
      &.del:hover, &.confirm { color: var(--status-error, #f4a493); }
      &.confirm { background: rgba(244, 164, 147, 0.16); }
    }
    .show { padding: 7px 14px; font-size: 14px; }
    .sub { color: rgba(248, 243, 234, 0.6); font-size: 13px; }
    .warn { color: var(--status-warn, #f0b26b); font-size: 13px; }
    .error { color: var(--status-error, #f4a493); font-weight: 600; }
    .ok { color: var(--status-ok, #9fd8a4); font-weight: 600; }
    @media (max-width: 480px) {
      li { flex-wrap: wrap; }
      .who { flex-basis: calc(100% - 40px); }
      .show { margin-inline-start: auto; }
    }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class SlidesPanel {
  private readonly api = inject(ShowApi);
  private readonly content = inject(ContentApi);

  /** השקופית שמוצגת עכשיו במסך */
  readonly currentId = input<number | null>(null);
  /** השלט מחזיק את מצב המסך: מעדכנים אותו אחרי "הצגה" */
  readonly stateChange = output<ShowState>();

  protected readonly slides = signal<ShowSlide[]>([]);
  protected readonly draft = signal<ShowSlideDraft | null>(null);
  protected readonly uploading = signal<UploadKind | null>(null);
  protected readonly progress = signal(0);
  protected readonly saving = signal(false);
  protected readonly busy = signal(false);
  protected readonly confirmDelete = signal<number | null>(null);
  protected readonly message = signal<{ ok: boolean; text: string } | null>(null);
  protected readonly canPlay = canPlayVideo;

  constructor() {
    void this.load();
  }

  protected isUpload(url: string | null): boolean {
    return !!url && url.startsWith('/media/video/');
  }

  protected describe(s: ShowSlide): string {
    const parts = [s.videoUrl ? 'סרטון' : null, s.imageUrl ? 'תמונה' : null, s.audioUrl ? 'קריינות' : null, s.body ? 'טקסט' : null, s.isActive ? null : 'כבויה'];
    return parts.filter(Boolean).join(' · ') || 'כותרת בלבד';
  }

  protected edit(s: ShowSlide | null): void {
    this.message.set(null);
    this.draft.set(s ? { slideId: s.slideId, title: s.title, body: s.body, imageUrl: s.imageUrl, audioUrl: s.audioUrl, videoUrl: s.videoUrl, isActive: s.isActive } : { ...EMPTY });
  }

  protected patch(p: Partial<ShowSlideDraft>): void {
    this.draft.update((d) => (d ? { ...d, ...p } : d));
  }

  protected async pick(kind: UploadKind, e: Event): Promise<void> {
    const input = e.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.uploading.set(kind);
    this.progress.set(0);
    this.message.set(null);
    try {
      if (kind === 'image') this.patch({ imageUrl: await this.content.uploadImage(file) });
      else if (kind === 'audio') this.patch({ audioUrl: await this.content.uploadAudio(file) });
      else this.patch({ videoUrl: await this.content.uploadVideo(file, (p) => this.progress.set(p)) });
    } catch (err) {
      const status = err instanceof HttpErrorResponse ? (err.status === 413 ? 'TooBig' : err.error?.status) : undefined;
      this.message.set({ ok: false, text: uploadError(status) });
    } finally {
      this.uploading.set(null);
    }
  }

  protected async save(): Promise<void> {
    const d = this.draft();
    if (!d) return;
    if (!d.title.trim()) {
      this.message.set({ ok: false, text: 'צריך כותרת.' });
      return;
    }
    this.saving.set(true);
    try {
      await this.api.saveSlide(d);
      this.draft.set(null);
      this.message.set({ ok: true, text: 'השקופית נשמרה.' });
      await this.load();
    } catch (err) {
      const field = err instanceof HttpErrorResponse ? err.error?.field : null;
      this.message.set({
        ok: false,
        text: field === 'videoUrl' ? 'קישור הסרטון צריך להתחיל ב־https://' : field === 'body' ? 'הטקסט ארוך מדי.' : 'השמירה נכשלה.',
      });
    } finally {
      this.saving.set(false);
    }
  }

  protected async remove(s: ShowSlide): Promise<void> {
    if (this.confirmDelete() !== s.slideId) {
      this.confirmDelete.set(s.slideId);
      setTimeout(() => this.confirmDelete.update((id) => (id === s.slideId ? null : id)), 4000);
      return;
    }
    this.confirmDelete.set(null);
    try {
      await this.api.deleteSlide(s.slideId);
      if (this.draft()?.slideId === s.slideId) this.draft.set(null);
      this.message.set({ ok: true, text: 'השקופית נמחקה.' });
      await this.load();
    } catch {
      this.message.set({ ok: false, text: 'המחיקה נכשלה.' });
    }
  }

  protected async move(i: number, dir: -1 | 1): Promise<void> {
    const list = [...this.slides()];
    const j = i + dir;
    if (j < 0 || j >= list.length) return;
    [list[i], list[j]] = [list[j], list[i]];
    this.slides.set(list);
    this.saving.set(true);
    try {
      await this.api.reorderSlides(list.map((s) => s.slideId));
    } catch {
      this.message.set({ ok: false, text: 'שינוי הסדר נכשל.' });
      await this.load();
    } finally {
      this.saving.set(false);
    }
  }

  protected async show(s: ShowSlide): Promise<void> {
    this.busy.set(true);
    try {
      this.stateChange.emit(await this.api.showSlide(s.slideId));
      this.message.set(null);
    } catch {
      this.message.set({ ok: false, text: 'ההצגה נכשלה.' });
    } finally {
      this.busy.set(false);
    }
  }

  private async load(): Promise<void> {
    try {
      this.slides.set(await this.api.slides());
    } catch {
      // ננסה שוב בפעם הבאה
    }
  }
}
