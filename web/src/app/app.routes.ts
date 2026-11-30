import { Routes } from '@angular/router';
import { adminGuard } from './core/auth/admin-guard';
import { authGuard } from './core/auth/auth-guard';
import { pointsGuard } from './core/points/points-guard';
import { lockGuard, saveTheDateScreenGuard } from './core/save-the-date/lock-guard';

export const routes: Routes = [
  // lockGuard: בזמן Save the date מוזמנים מגיעים רק למסך הנעילה (המנהל ממשיך כרגיל)
  { path: '', pathMatch: 'full', canActivate: [lockGuard], loadComponent: () => import('./features/splash/splash-page') },
  { path: 'login', canActivate: [lockGuard], loadComponent: () => import('./features/login/login-page') },
  {
    path: 'save-the-date',
    canActivate: [saveTheDateScreenGuard],
    loadComponent: () => import('./features/save-the-date/save-the-date-page'),
  },
  { path: 'admin', loadChildren: () => import('./features/admin/admin.routes') },
  // מצגת למסך הגדול: נפתחת במחשב של מי שמפעיל, אחרי כניסת מנהל
  { path: 'show', canActivate: [adminGuard], loadComponent: () => import('./features/show/show-page') },
  {
    path: '',
    canActivate: [lockGuard, authGuard],
    canActivateChild: [lockGuard],
    loadComponent: () => import('./layout/shell/shell'),
    children: [
      { path: 'home', loadComponent: () => import('./features/home/home-page') },
      { path: 'leaderboard', loadComponent: () => import('./features/leaderboard/leaderboard-page') },
      // תוצאות וסטטיסטיקות: הדף עצמו מציג "יפורסם בסוף" עד שהמנהל מסיים את המשחק
      { path: 'results', loadComponent: () => import('./features/dashboard/results-page') },
      { path: 'greetings', loadComponent: () => import('./features/greetings/greetings-page') },
      { path: 'photos', loadComponent: () => import('./features/photos/photos-page') },
      { path: 'game', loadChildren: () => import('./features/game/game.routes') },
      { path: 'program', loadComponent: () => import('./features/program/program-page') },
      // הגמר המוזיקלי: הדף עצמו מציג "יתחיל באולם" כשהגמר לא פעיל
      { path: 'music', loadComponent: () => import('./features/music/music-page') },
      // נקודות ומשימות: רק כשהמודול דלוק (אחרת חזרה לבית)
      { path: 'me', canActivate: [pointsGuard], loadComponent: () => import('./features/wallet/wallet-page') },
      {
        path: 'missions',
        canActivate: [pointsGuard],
        data: { feature: 'missions' },
        loadComponent: () => import('./features/missions/missions-page'),
      },
      {
        path: 'shop',
        canActivate: [pointsGuard],
        data: { feature: 'rewards' },
        loadComponent: () => import('./features/shop/shop-page'),
      },
      {
        path: 'feed',
        canActivate: [pointsGuard],
        data: { feature: 'missions' },
        loadComponent: () => import('./features/feed/feed-page'),
      },
      {
        path: 'auction',
        canActivate: [pointsGuard],
        data: { feature: 'auctions' },
        loadComponent: () => import('./features/auction/auction-page'),
      },
      {
        path: 'gift',
        canActivate: [pointsGuard],
        data: { feature: 'gifts' },
        loadComponent: () => import('./features/gift/gift-page'),
      },
      {
        path: 'missions/:id',
        canActivate: [pointsGuard],
        data: { feature: 'missions' },
        loadComponent: () => import('./features/missions/mission-page'),
      },
    ],
  },
  { path: '**', redirectTo: '' },
];
