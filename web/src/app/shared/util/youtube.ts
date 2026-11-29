/** מזהה סרטון מקישור YouTube (watch, youtu.be, shorts, embed). */
export function youTubeId(url: string | null): string | null {
  if (!url) return null;
  const m = url.match(/(?:youtu\.be\/|[?&]v=|\/embed\/|\/shorts\/)([\w-]{11})/);
  return m ? m[1] : null;
}

/** קישור ישיר לקובץ וידאו (לא YouTube) */
export const VIDEO_FILE_RE = /\.(mp4|webm|mov|m4v)(\?|#|$)/i;

/** אפשר לנגן את הקישור במסך הגדול? (YouTube או קובץ וידאו) */
export function canPlayVideo(url: string | null): boolean {
  return !!url && (youTubeId(url) !== null || VIDEO_FILE_RE.test(url));
}
