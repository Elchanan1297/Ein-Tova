import { Pipe, PipeTransform } from '@angular/core';

/**
 * כתובת לנגן שמע/וידאו (<audio>, new Audio). הנגן מבקש את הקובץ בחלקים (Range),
 * וה־Service Worker של Angular לא יודע לשמור תשובה חלקית: הקובץ לא נטען, או שאי אפשר לקפוץ לאמצע.
 * לכן קבצים מ־/media עוקפים אותו (בפיתוח אין SW, ואין שינוי).
 */
export function mediaSrc(url: string): string;
export function mediaSrc(url: string | null | undefined): string | null;
export function mediaSrc(url: string | null | undefined): string | null {
  if (!url) return null;
  if (!url.startsWith('/media/') || /[?&]ngsw-bypass/.test(url)) return url;
  return url + (url.includes('?') ? '&' : '?') + 'ngsw-bypass=1';
}

/** בתבנית: <audio [src]="url | mediaSrc"> */
@Pipe({ name: 'mediaSrc' })
export class MediaSrcPipe implements PipeTransform {
  transform(url: string | null | undefined): string | null {
    return mediaSrc(url);
  }
}
