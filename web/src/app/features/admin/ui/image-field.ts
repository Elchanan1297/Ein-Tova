import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, inject, input, model, signal } from '@angular/core';
import { Icon } from '../../../shared/ui/icon/icon';
import { ContentApi, uploadError } from '../data/content-api';

/**
 * שדה תמונה בניהול (משימה, תגמול, מכירה, הגרלה): העלאה מהמחשב או מהטלפון, תצוגה מקדימה, החלפה והסרה.
 * השרת מקטין ל־WebP ומחזיר כתובת /media/..., והיא נשמרת בשדה (value).
 */
@Component({
  selector: 'app-image-field',
  imports: [Icon],
  template: `
    <span class="lbl">{{ label() }} <small>לא חובה</small></span>
    <div class="row">
      @if (value()) {
        <img class="thumb" [src]="value()" alt="" />
      }
      <label class="pill up" [class.busy]="busy()">
        <app-icon name="upload" />
        {{ busy() ? 'מעלה…' : value() ? 'החלפה' : 'העלאת תמונה' }}
        <input type="file" accept="image/*" [disabled]="busy()" (change)="pick($event)" />
      </label>
      @if (value() && !busy()) {
        <button type="button" class="pill" (click)="value.set('')"><app-icon name="trash" /> הסרה</button>
      }
    </div>
    @if (error(); as e) {
      <small class="err" role="alert">{{ e }}</small>
    }
  `,
  styles: `
    :host { display: grid; gap: 6px; }
    .lbl small { opacity: 0.6; font-weight: 400; }
    .row { display: flex; flex-wrap: wrap; align-items: center; gap: 10px; }
    .thumb { width: 64px; height: 64px; object-fit: cover; border-radius: 12px; border: 1px solid rgba(217, 182, 111, 0.35); }
    .pill {
      position: relative; display: inline-flex; align-items: center; gap: 6px; cursor: pointer;
      padding: 8px 14px; border-radius: 999px; font: inherit; font-size: 14px; font-weight: 600;
      color: var(--color-cream, #f8f3ea); background: rgba(248, 243, 234, 0.06); border: 1px solid rgba(217, 182, 111, 0.4);
    }
    .pill:hover { background: rgba(217, 182, 111, 0.14); }
    .pill:focus-within, .pill:focus-visible { outline: 2px solid var(--color-gold, #d9b66f); outline-offset: 2px; }
    .up { color: var(--color-gold, #d9b66f); }
    .up input { position: absolute; inset: 0; opacity: 0; cursor: pointer; }
    .up.busy { opacity: 0.7; }
    .pill app-icon { width: 16px; height: 16px; }
    .err { color: var(--status-error, #e88); }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ImageField {
  private readonly api = inject(ContentApi);

  readonly label = input('תמונה');
  readonly value = model('');

  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);

  protected async pick(e: Event): Promise<void> {
    const el = e.target as HTMLInputElement;
    const file = el.files?.[0];
    el.value = '';
    if (!file) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      this.value.set(await this.api.uploadImage(file));
    } catch (err) {
      this.error.set(uploadError(err instanceof HttpErrorResponse ? err.error?.status : undefined));
    } finally {
      this.busy.set(false);
    }
  }
}
