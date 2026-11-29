import { ChangeDetectionStrategy, Component, computed, input, signal } from '@angular/core';
import { EyeLoader } from '../../../shared/ui/eye-loader/eye-loader';
import { Icon } from '../../../shared/ui/icon/icon';
import { MissionInputComponent, MissionInputContext } from './mission-input';

/** הצלע הארוכה אחרי הקטנה בטלפון. חוסך זמן העלאה באולם (4G); השרת מקודד שוב ל־WebP */
const MAX_SIDE = 1600;

/** תמונה מהמצלמה או מהגלריה. מוקטנת בטלפון לפני השליחה */
@Component({
  selector: 'app-image-input',
  imports: [Icon, EyeLoader],
  template: `
    <label class="pick b lg press" for="mi-img">
      <app-icon name="image" />
      <span>{{ shown() ? 'להחליף תמונה' : 'בחירת תמונה' }}</span>
    </label>
    <input id="mi-img" class="visually-hidden" type="file" accept="image/*" (change)="pick($event)" />
    @if (busy()) {
      <app-eye-loader [size]="36" label="מכין את התמונה" />
    } @else if (shown(); as src) {
      <img class="preview" [src]="src" alt="התמונה שבחרת" />
    }
    @if (error()) {
      <p class="err" role="alert">{{ error() }}</p>
    }
  `,
  styleUrl: './inputs.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ImageInput implements MissionInputComponent {
  readonly ctx = input.required<MissionInputContext>();
  protected readonly busy = signal(false);
  protected readonly error = signal<string | null>(null);
  protected readonly shown = computed(() => this.ctx().draft().preview ?? this.ctx().existingMediaUrl);

  protected async pick(e: Event): Promise<void> {
    const file = (e.target as HTMLInputElement).files?.[0];
    if (!file) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      const blob = await shrink(file);
      const old = this.ctx().draft().preview;
      if (old) URL.revokeObjectURL(old);
      this.ctx().draft.update((d) => ({ ...d, file: blob, preview: URL.createObjectURL(blob) }));
    } catch {
      this.error.set('לא הצלחנו לפתוח את התמונה. נסו תמונה אחרת.');
    } finally {
      this.busy.set(false);
    }
  }
}

/** הקטנה ל־JPEG. אם הדפדפן לא מצליח לפענח (נדיר), נשלח את המקור והשרת יחליט */
async function shrink(file: File): Promise<Blob> {
  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
  } catch {
    if (file.size > 15 * 1024 * 1024) throw new Error('too big');
    return file;
  }
  const scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height));
  const w = Math.round(bitmap.width * scale);
  const h = Math.round(bitmap.height * scale);
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  canvas.getContext('2d')!.drawImage(bitmap, 0, 0, w, h);
  bitmap.close();
  return new Promise((resolve, reject) =>
    canvas.toBlob((b) => (b ? resolve(b) : reject(new Error('encode'))), 'image/jpeg', 0.86),
  );
}
