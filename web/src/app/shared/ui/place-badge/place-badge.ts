import { ChangeDetectionStrategy, Component, computed, input } from '@angular/core';

let seq = 0;

const METAL = {
  1: { hi: '#F8E6B0', mid: '#D9B66F', lo: '#9A7634' },
  2: { hi: '#F4F6FC', mid: '#BFC8DD', lo: '#7C86A3' },
  3: { hi: '#F3D2AA', mid: '#C98E5A', lo: '#8A5A33' },
} as const;

/** סמל מקום: גביע זהב למנצח, מדליה כסופה ומדליה ארד לשני ושלישי. הגודל מבחוץ (width). */
@Component({
  selector: 'app-place-badge',
  host: { 'aria-hidden': 'true' },
  template: `
    <svg viewBox="0 0 64 64" focusable="false">
      <defs>
        <linearGradient [attr.id]="gid()" x1="0" y1="0" x2="0.8" y2="1">
          <stop offset="0" [attr.stop-color]="m().hi" />
          <stop offset="0.5" [attr.stop-color]="m().mid" />
          <stop offset="1" [attr.stop-color]="m().lo" />
        </linearGradient>
      </defs>
      @if (place() === 1) {
        <g [attr.fill]="'url(#' + gid() + ')'">
          <path d="M18 14H9c0 10 4 16 12 18" fill="none" [attr.stroke]="'url(#' + gid() + ')'" stroke-width="3" stroke-linecap="round" />
          <path d="M46 14h9c0 10-4 16-12 18" fill="none" [attr.stroke]="'url(#' + gid() + ')'" stroke-width="3" stroke-linecap="round" />
          <path d="M17 8h30v16c0 11-6 18-15 18S17 35 17 24z" />
          <rect x="29" y="41" width="6" height="8" />
          <path d="M22 49h20l2 7H20z" />
        </g>
        <path d="M22 11h4v13c0 7 2 11 5 14-6-2-9-8-9-15z" fill="#fff" opacity="0.32" />
        <path d="M32 15.5l2.1 4.6 5 .6-3.7 3.4 1 5-4.4-2.5-4.4 2.5 1-5-3.7-3.4 5-.6z" [attr.fill]="m().lo" opacity="0.55" />
      } @else {
        <path d="M20 3h10l6 19H26z" fill="#2F3659" [attr.stroke]="m().mid" stroke-width="1" stroke-linejoin="round" />
        <path d="M44 3H34l-6 19h10z" fill="#3A4370" [attr.stroke]="m().mid" stroke-width="1" stroke-linejoin="round" />
        <circle cx="32" cy="41" r="17" [attr.fill]="'url(#' + gid() + ')'" />
        <circle cx="32" cy="41" r="12.5" fill="none" [attr.stroke]="m().lo" stroke-width="1" opacity="0.55" />
        <text x="32" y="47.5" text-anchor="middle" font-family="Assistant, sans-serif" font-size="18" font-weight="800" [attr.fill]="m().lo">{{ place() }}</text>
      }
    </svg>
  `,
  styles: `
    :host { display: inline-block; width: 44px; line-height: 0; filter: drop-shadow(0 3px 5px rgba(3, 10, 25, 0.4)); }
    svg { width: 100%; height: auto; display: block; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PlaceBadge {
  readonly place = input.required<1 | 2 | 3>();
  protected readonly m = computed(() => METAL[this.place()]);
  protected readonly gid = computed(() => this.id);
  private readonly id = `pbg${++seq}`;
}
