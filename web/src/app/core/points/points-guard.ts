import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { ConfigStore } from '../config/config-store';

/** מודול כבוי = אין מסך: חזרה לבית (בלי שגיאה) */
export const pointsGuard: CanActivateFn = async (route) => {
  const config = inject(ConfigStore);
  const router = inject(Router);
  const cfg = await config.ready();
  const need = route.data?.['feature'] === 'missions' ? cfg?.points?.missionsEnabled : cfg?.points?.pointsEnabled;
  return need === true ? true : router.createUrlTree(['/home']);
};
