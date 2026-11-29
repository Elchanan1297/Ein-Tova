import { ChangeDetectionStrategy, Component, DestroyRef, computed, inject, input, signal } from '@angular/core';
import { Icon } from '../../../shared/ui/icon/icon';
import { MissionInputComponent, MissionInputContext } from './mission-input';

const MAX_SEC = 60;

/** הקלטה קצרה (עד דקה). ספארי מקליט mp4/aac, כרום webm/opus; השרת שומר כמו שהוא */
@Component({
  selector: 'app-audio-input',
  imports: [Icon],
  template: `
    @if (!supported) {
      <p class="err" role="alert">הדפדפן הזה לא מאפשר הקלטה. נסו מהטלפון בדפדפן אחר.</p>
    } @else if (recording()) {
      <button type="button" class="rec b lg press on" (click)="stop()">
        <span class="pulse" aria-hidden="true"></span>
        <span>עצירה · {{ left() }} שניות</span>
      </button>
    } @else {
      <button type="button" class="rec b lg press" (click)="start()">
        <app-icon name="mic" />
        <span>{{ shown() ? 'להקליט מחדש' : 'התחלת הקלטה' }}</span>
      </button>
    }
    @if (shown(); as src) {
      <audio class="player" controls [src]="src"></audio>
    }
    @if (error()) {
      <p class="err" role="alert">{{ error() }}</p>
    }
    <small class="count">עד דקה אחת</small>
  `,
  styleUrl: './inputs.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class AudioInput implements MissionInputComponent {
  readonly ctx = input.required<MissionInputContext>();
  protected readonly supported = typeof MediaRecorder !== 'undefined' && !!navigator.mediaDevices?.getUserMedia;
  protected readonly recording = signal(false);
  protected readonly elapsed = signal(0);
  protected readonly error = signal<string | null>(null);
  protected readonly left = computed(() => Math.max(0, MAX_SEC - this.elapsed()));
  protected readonly shown = computed(() => this.ctx().draft().preview ?? this.ctx().existingMediaUrl);

  private recorder: MediaRecorder | null = null;
  private stream: MediaStream | null = null;
  private timer: ReturnType<typeof setInterval> | undefined;

  constructor() {
    inject(DestroyRef).onDestroy(() => this.cleanup());
  }

  protected async start(): Promise<void> {
    this.error.set(null);
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({ audio: true });
    } catch {
      this.error.set('צריך לאשר גישה למיקרופון כדי להקליט.');
      return;
    }
    const type = ['audio/mp4', 'audio/webm;codecs=opus', 'audio/webm'].find((t) => MediaRecorder.isTypeSupported(t));
    const rec = new MediaRecorder(this.stream, type ? { mimeType: type, audioBitsPerSecond: 64000 } : undefined);
    const chunks: Blob[] = [];
    rec.ondataavailable = (e) => e.data.size && chunks.push(e.data);
    rec.onstop = () => {
      const blob = new Blob(chunks, { type: rec.mimeType || 'audio/mp4' });
      const old = this.ctx().draft().preview;
      if (old) URL.revokeObjectURL(old);
      this.ctx().draft.update((d) => ({ ...d, file: blob, preview: URL.createObjectURL(blob) }));
      this.cleanup();
    };
    this.recorder = rec;
    rec.start();
    this.elapsed.set(0);
    this.recording.set(true);
    this.timer = setInterval(() => {
      this.elapsed.update((s) => s + 1);
      if (this.elapsed() >= MAX_SEC) this.stop();
    }, 1000);
  }

  protected stop(): void {
    clearInterval(this.timer);
    this.recording.set(false);
    if (this.recorder?.state === 'recording') this.recorder.stop();
  }

  private cleanup(): void {
    clearInterval(this.timer);
    this.stream?.getTracks().forEach((t) => t.stop());
    this.stream = null;
    this.recorder = null;
  }
}
