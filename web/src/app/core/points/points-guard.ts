import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { ConfigStore } from '../config/config-store';

/** מודול כבוי = אין מסך: חזרה לבית (בלי שגיאה) */
export const pointsGuard: CanActivateFn = async (route) => {
  const config = inject(ConfigStore);
  const router = inject(Router);
  const cfg = await config.ready();
  const p = cfg?.points;
  const feature = route.data?.['feature'] as string | undefined;
  const need =
    feature === 'missions' ? p?.missionsEnabled
    : feature === 'rewards' ? p?.rewardsEnabled || p?.rafflesEnabled
    : feature === 'gifts' ? p?.giftsEnabled
    : feature === 'auctions' ? p?.auctionsEnabled
    : p?.pointsEnabled;
  return need === true ? true : router.createUrlTree(['/home']);
};
