import {
  ChangeDetectionStrategy, Component, DestroyRef, ElementRef, afterNextRender, computed, effect, inject, input, output, viewChild,
} from '@angular/core';
import { VIDEO_FILE_RE as FILE_RE, youTubeId } from '../../../shared/util/youtube';

// --- מינימום מה־IFrame API של YouTube (נטען רק כשיש סרטון) ---
interface YtPlayer {
  playVideo(): void;
  pauseVideo(): void;
  mute(): void;
  getPlayerState(): number;
  destroy(): void;
}
interface YtNamespace {
  Player: new (el: HTMLElement, opts: object) => YtPlayer;
}
declare global {
  interface Window { YT?: YtNamespace; onYouTubeIframeAPIReady?: () => void }
}
const YT_PLAYING = 1, YT_ENDED = 0;

let ytApi: Promise<YtNamespace> | null = null;
function loadYouTube(): Promise<YtNamespace> {
  return (ytApi ??= new Promise((resolve, reject) => {
    if (window.YT?.Player) return resolve(window.YT);
    window.onYouTubeIframeAPIReady = () => resolve(window.YT!);
    const s = document.createElement('script');
    s.src = 'https://www.youtube.com/iframe_api';
    s.onerror = () => { ytApi = null; reject(new Error('YouTube API')); };
    document.head.appendChild(s);
  }));
}

/**
 * סרטון ברכה במסך הגדול: מתחיל לנגן מיד (עם קול, אחרי "התחלת המצגת"), נעצר מהשלט,
 * ומודיע כשנגמר כדי שהמצגת תעבור לברכה הבאה.
 */
@Component({
  selector: 'app-show-video',
  template: `
    @if (fileUrl(); as src) {
      <video #file [src]="src" autoplay playsinline (ended)="ended.emit()" (error)="failed.emit()"></video>
    } @else {
      <div #yt></div>
    }
  `,
  styles: `
    :host { display: block; width: 100%; height: 100%; background: #000; }
    video, :host ::ng-deep iframe { display: block; width: 100%; height: 100%; border: 0; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ShowVideo {
  readonly url = input.required<string>();
  readonly paused = input(false);
  readonly ended = output<void>();
  readonly failed = output<void>();

  protected readonly fileUrl = computed(() => (FILE_RE.test(this.url()) ? this.url() : null));
  private readonly ytHost = viewChild<ElementRef<HTMLElement>>('yt');
  private readonly file = viewChild<ElementRef<HTMLVideoElement>>('file');
  private player: YtPlayer | null = null;
  private ready = false;
  private destroyed = false;

  constructor() {
    afterNextRender(() => void this.createYouTube());

    effect(() => {
      const paused = this.paused();
      const v = this.file()?.nativeElement;
      if (v) {
        if (paused) v.pause();
        else v.play().catch(() => { v.muted = true; void v.play().catch(() => this.failed.emit()); });
      }
      if (this.player && this.ready) {
        if (paused) this.player.pauseVideo();
        else this.player.playVideo();
      }
    });

    inject(DestroyRef).onDestroy(() => {
      this.destroyed = true;
      this.player?.destroy();
    });
  }

  private async createYouTube(): Promise<void> {
    const id = youTubeId(this.url());
    const host = this.ytHost()?.nativeElement;
    if (!id || !host) return;
    try {
      const YT = await loadYouTube();
      if (this.destroyed) return;
      this.player = new YT.Player(host, {
        videoId: id,
        host: 'https://www.youtube-nocookie.com',
        playerVars: { autoplay: 1, rel: 0, playsinline: 1, controls: 0, modestbranding: 1, iv_load_policy: 3 },
        events: {
          onReady: () => {
            this.ready = true;
            if (this.paused()) return this.player?.pauseVideo();
            this.player?.playVideo();
            // אם הדפדפן חסם ניגון עם קול: בלי קול, העיקר שהברכה רצה
            setTimeout(() => {
              if (!this.destroyed && !this.paused() && this.player?.getPlayerState() !== YT_PLAYING) {
                this.player?.mute();
                this.player?.playVideo();
              }
            }, 2500);
          },
          onStateChange: (e: { data: number }) => { if (e.data === YT_ENDED) this.ended.emit(); },
          onError: () => this.failed.emit(),
        },
      });
    } catch {
      this.failed.emit();
    }
  }
}
