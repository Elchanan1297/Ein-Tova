import { ChangeDetectionStrategy, Component, DestroyRef, ElementRef, computed, inject, input, model, signal, viewChild } from '@angular/core';
import { Icon } from '../../../../shared/ui/icon/icon';
import { mediaSrc } from '../../../../shared/util/media-src';

/** 83.4 → "1:23.4" */
export function formatSec(sec: number | null | undefined): string {
  if (sec == null || !isFinite(sec)) return '0:00';
  const m = Math.floor(sec / 60);
  const s = sec - m * 60;
  const whole = Math.floor(s);
  const tenth = Math.round((s - whole) * 10);
  return `${m}:${String(whole).padStart(2, '0')}${tenth && tenth < 10 ? '.' + tenth : ''}`;
}

const round = (n: number) => Math.round(n * 10) / 10;

/**
 * נגן לבחירת קטע מתוך שיר: השמעה חופשית, קפיצה בפס, "התחלה כאן" / "סוף כאן", והשמעת הקטע בלבד.
 * start ו־len בשניות (two-way). בלי קובץ: הודעה בלבד.
 */
@Component({
  selector: 'app-audio-clip',
  imports: [Icon],
  templateUrl: './audio-clip.html',
  styleUrl: './audio-clip.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class AudioClip {
  private readonly audio = viewChild<ElementRef<HTMLAudioElement>>('audio');

  readonly src = input<string | null>(null);
  /** תווית לנגישות (למשל "הקטע בשאלה") */
  readonly label = input('קטע');
  readonly start = model(0);
  readonly len = model(15);
  /** אורך מקסימלי לקטע (בשאלה 600, אחרי החשיפה 900) */
  readonly maxLen = input(600);

  protected readonly duration = signal(0);
  protected readonly current = signal(0);
  protected readonly playing = signal(false);
  protected readonly segmentOnly = signal(false);
  protected readonly failed = signal(false);
  protected readonly fmt = formatSec;
  protected readonly playSrc = computed(() => mediaSrc(this.src()));

  protected readonly end = computed(() => this.start() + this.len());
  /** הקטע חורג מאורך השיר */
  protected readonly overflow = computed(() => this.duration() > 0 && this.end() > this.duration() + 0.05);
  protected readonly regionStart = computed(() => (this.duration() ? (100 * this.start()) / this.duration() : 0));
  protected readonly regionWidth = computed(() =>
    this.duration() ? (100 * Math.min(this.len(), Math.max(0, this.duration() - this.start()))) / this.duration() : 0,
  );

  constructor() {
    inject(DestroyRef).onDestroy(() => this.audio()?.nativeElement.pause());
  }

  protected onMeta(a: HTMLAudioElement): void {
    this.failed.set(false);
    this.duration.set(a.duration || 0);
  }

  protected onTime(a: HTMLAudioElement): void {
    this.current.set(a.currentTime);
    if (this.segmentOnly() && a.currentTime >= this.end()) {
      a.pause();
      this.segmentOnly.set(false);
    }
  }

  protected toggle(): void {
    const a = this.audio()?.nativeElement;
    if (!a) return;
    this.segmentOnly.set(false);
    if (a.paused) void a.play().catch(() => this.failed.set(true));
    else a.pause();
  }

  protected playSegment(): void {
    const a = this.audio()?.nativeElement;
    if (!a) return;
    a.currentTime = this.start();
    this.segmentOnly.set(true);
    void a.play().catch(() => this.failed.set(true));
  }

  protected seek(value: string): void {
    const a = this.audio()?.nativeElement;
    if (!a) return;
    a.currentTime = +value;
    this.current.set(+value);
  }

  protected markStart(): void {
    const at = round(this.current());
    const end = this.end();
    this.start.set(at);
    // הסוף נשאר במקום אם אפשר; אחרת שומרים על האורך
    if (end > at + 0.5) this.len.set(round(Math.min(end - at, this.maxLen())));
  }

  protected markEnd(): void {
    const len = round(this.current() - this.start());
    if (len >= 1) this.len.set(Math.min(len, this.maxLen()));
  }

  protected setStart(v: string): void {
    const n = +v;
    if (isFinite(n) && n >= 0) this.start.set(round(n));
  }

  protected setLen(v: string): void {
    const n = +v;
    if (isFinite(n) && n > 0) this.len.set(round(Math.min(n, this.maxLen())));
  }
}
