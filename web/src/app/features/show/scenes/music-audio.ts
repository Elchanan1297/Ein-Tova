/** קטע לניגון: מאיזה קובץ, מאיזו שנייה וכמה זמן. key משתנה = מתחילים מההתחלה */
export interface MusicCue {
  key: string;
  src: string;
  start: number;
  len: number;
}

const FADE_IN = 0.25;
const FADE_OUT = 1.2;

/**
 * נגן הגמר במסך: אלמנט אודיו אחד דרך Web Audio, עם עוצמה (כניסה ויציאה רכות) ו־AnalyserNode לגלי הקול.
 * הקטע נעצר לבד בסוף (start + len). בלי Web Audio (דפדפן ישן) מנגן רגיל, והגלים מונפשים בלי סנכרון.
 */
export class MusicAudio {
  readonly el = new Audio();
  analyser: AnalyserNode | null = null;
  private ctx: AudioContext | null = null;
  private gain: GainNode | null = null;
  private cue: MusicCue | null = null;
  private stopTimer: ReturnType<typeof setTimeout> | undefined;
  private paused = false;
  /** עולה בכל קטע חדש / עצירה: פעולה שהתחילה לפני כן ונגמרה מאוחר לא מנגנת */
  private gen = 0;
  private disposed = false;
  /** נקרא כשהניגון נכשל (קובץ חסר / תקול) */
  onError: (() => void) | null = null;
  /** נקרא כשהקטע הגיע לסוף */
  onEnd: (() => void) | null = null;

  constructor() {
    this.el.preload = 'auto';
    this.el.addEventListener('error', () => this.cue && this.onError?.());
    this.el.addEventListener('timeupdate', () => this.checkEnd());
  }

  get playing(): boolean {
    return !this.el.paused;
  }

  /** קטע חדש (או אותו קטע מההתחלה כשה־key השתנה). null = עצירה רכה */
  async play(cue: MusicCue | null): Promise<void> {
    if (this.disposed || cue?.key === this.cue?.key) return;
    this.cue = cue;
    const gen = ++this.gen;
    clearTimeout(this.stopTimer);
    this.stopTimer = undefined;
    if (!cue) {
      this.fadeOutAndPause();
      return;
    }
    this.ensureGraph();
    // הקטע הקודם נעצר מיד: לא שומעים אותו בזמן שהחדש נטען
    this.ramp(0, 0);
    this.el.pause();
    const abs = new URL(cue.src, location.href).href;
    if (this.el.src !== abs) this.el.src = abs;
    await this.seek(cue.start);
    if (gen !== this.gen || this.disposed) return; // בינתיים הגיע קטע אחר
    if (!this.paused) await this.start(gen);
  }

  setPaused(paused: boolean): void {
    this.paused = paused;
    if (!this.cue || this.disposed) return;
    if (paused) this.el.pause();
    else if (this.el.paused && this.el.currentTime < this.cue.start + this.cue.len - 0.1) void this.start(this.gen);
  }

  dispose(): void {
    this.disposed = true;
    this.gen++;
    this.cue = null;
    clearTimeout(this.stopTimer);
    this.el.pause();
    this.el.removeAttribute('src');
    void this.ctx?.close();
  }

  private async start(gen: number): Promise<void> {
    try {
      await this.ctx?.resume();
      // בזמן ההמתנה: עצירה, קטע אחר או סגירת המסך
      if (gen !== this.gen || this.paused || this.disposed) return;
      await this.el.play();
      if (gen !== this.gen || this.paused || this.disposed) {
        this.el.pause();
        return;
      }
      this.ramp(1, FADE_IN);
    } catch (e) {
      if ((e as Error)?.name !== 'AbortError') this.onError?.();
    }
  }

  private checkEnd(): void {
    const c = this.cue;
    if (!c || this.el.paused) return;
    const left = c.start + c.len - this.el.currentTime;
    if (left <= FADE_OUT && !this.stopTimer) {
      this.ramp(0, Math.max(0.05, left));
      this.stopTimer = setTimeout(() => {
        this.el.pause();
        this.stopTimer = undefined;
        if (this.cue === c) this.onEnd?.();
      }, Math.max(50, left * 1000));
    }
  }

  private fadeOutAndPause(): void {
    if (this.el.paused) return;
    const gen = this.gen;
    this.ramp(0, 0.6);
    setTimeout(() => { if (gen === this.gen) this.el.pause(); }, 650);
  }

  private seek(at: number): Promise<void> {
    return new Promise((resolve) => {
      const go = () => {
        try { this.el.currentTime = at; } catch { /* עוד לא נטען */ }
        resolve();
      };
      if (this.el.readyState >= 1) go();
      else this.el.addEventListener('loadedmetadata', go, { once: true });
      // קובץ שלא נטען: לא לחכות לנצח
      setTimeout(resolve, 4000);
    });
  }

  private ensureGraph(): void {
    if (this.ctx || typeof AudioContext === 'undefined') return;
    try {
      this.ctx = new AudioContext();
      const src = this.ctx.createMediaElementSource(this.el);
      this.gain = this.ctx.createGain();
      this.analyser = this.ctx.createAnalyser();
      this.analyser.fftSize = 256;
      this.analyser.smoothingTimeConstant = 0.78;
      src.connect(this.gain).connect(this.analyser).connect(this.ctx.destination);
    } catch {
      this.ctx = null;
      this.gain = null;
      this.analyser = null;
    }
  }

  private ramp(to: number, sec: number): void {
    if (this.stopTimer && to > 0) {
      clearTimeout(this.stopTimer);
      this.stopTimer = undefined;
    }
    if (!this.gain || !this.ctx) {
      this.el.volume = to;
      return;
    }
    const g = this.gain.gain, t = this.ctx.currentTime;
    g.cancelScheduledValues(t);
    g.setValueAtTime(g.value, t);
    g.linearRampToValueAtTime(to, t + sec);
  }
}
