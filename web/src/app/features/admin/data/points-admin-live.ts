import { DestroyRef, inject } from '@angular/core';
import type { HubConnection } from '@microsoft/signalr';
import { AdminSession } from '../../../core/auth/admin-session';

/**
 * חיבור חי של מסך ניהול ל־/hubs/points (קבוצת המנהלים). onChange נקרא אחרי שקט קצר,
 * בכל חיבור מחדש, ובגיבוי כל 20 שניות. נקרא בתוך constructor של קומפוננטה.
 */
export function connectPointsAdmin(onChange: () => void, pollMs = 20_000): void {
  const session = inject(AdminSession);
  let hub: HubConnection | null = null;
  let debounce: ReturnType<typeof setTimeout> | undefined;
  let destroyed = false;
  const changed = () => {
    clearTimeout(debounce);
    debounce = setTimeout(onChange, 600);
  };
  const timer = setInterval(() => document.visibilityState === 'visible' && onChange(), pollMs);

  void (async () => {
    try {
      const { HubConnectionBuilder } = await import('@microsoft/signalr');
      if (destroyed) return;
      hub = new HubConnectionBuilder()
        .withUrl('/hubs/points', { accessTokenFactory: () => session.token() ?? '' })
        .withAutomaticReconnect()
        .build();
      hub.on('queueChanged', changed);
      hub.onreconnected(changed);
      await hub.start();
    } catch {
      // בלי חיבור חי: המשיכה הקבועה ממשיכה
    }
  })();

  inject(DestroyRef).onDestroy(() => {
    destroyed = true;
    clearInterval(timer);
    clearTimeout(debounce);
    void hub?.stop();
  });
}
