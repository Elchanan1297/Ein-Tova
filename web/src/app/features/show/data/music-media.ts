import { DestroyRef, Injectable, inject, signal } from '@angular/core';
import { mediaSrc } from '../../../shared/util/media-src';

/** מצב טעינה של קובץ: loading, ready (בזיכרון), failed (ננסה לנגן ישירות מהשרת) */
export type MediaStatus = 'loading' | 'ready' | 'failed';

/**
 * טעינה מוקדמת של שירי הגמר במחשב של המצגת: כל קובץ נטען פעם אחת לזיכרון (Blob),
 * כך שהניגון באולם מיידי ולא תלוי ברשת באותו רגע. קובץ שלא נטען מנוגן ישירות מהכתובת.
 */
@Injectable()
export class MusicMedia {
  private readonly urls = new Map<string, string>();
  private readonly pending = new Set<string>();
  readonly status = signal<ReadonlyMap<string, MediaStatus>>(new Map());

  constructor() {
    inject(DestroyRef).onDestroy(() => this.dispose());
  }

  /** הכתובת לניגון: מהזיכרון אם נטען, אחרת מהשרת */
  src(url: string): string {
    return this.urls.get(url) ?? mediaSrc(url);
  }

  /** טוען את מה שעוד לא נטען (עד 3 במקביל, כדי לא לחנוק רשת חלשה) */
  async preload(list: string[]): Promise<void> {
    const todo = [...new Set(list)].filter((u) => u && !this.urls.has(u) && !this.pending.has(u));
    if (!todo.length) return;
    todo.forEach((u) => this.pending.add(u));
    this.set(todo, 'loading');
    const queue = [...todo];
    const worker = async () => {
      for (let u = queue.shift(); u; u = queue.shift()) {
        try {
          const res = await fetch(mediaSrc(u), { cache: 'force-cache' });
          if (!res.ok) throw new Error(String(res.status));
          this.urls.set(u, URL.createObjectURL(await res.blob()));
          this.set([u], 'ready');
        } catch {
          this.set([u], 'failed');
        } finally {
          this.pending.delete(u);
        }
      }
    };
    await Promise.all([worker(), worker(), worker()]);
  }

  dispose(): void {
    this.urls.forEach((blob) => URL.revokeObjectURL(blob));
    this.urls.clear();
  }

  private set(list: string[], s: MediaStatus): void {
    this.status.update((m) => {
      const next = new Map(m);
      list.forEach((u) => next.set(u, s));
      return next;
    });
  }
}
