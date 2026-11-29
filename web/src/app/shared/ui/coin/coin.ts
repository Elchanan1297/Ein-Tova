import { ChangeDetectionStrategy, Component, input } from '@angular/core';

/**
 * המטבע של הנקודות: שפה זהובה, מרכז חצות וסמל העין (הלוגו עצמו לא משתנה).
 * הגודל מבחוץ (width/height). shine: ברק אחד כשמתקבלות נקודות (כבוי ב־reduced-motion).
 */
@Component({
  selector: 'app-coin',
  host: { '[class.shine]': 'shine()', 'aria-hidden': 'true' },
  template: `<img src="assets/logo/ein-tova-eye-symbol-dark.svg" alt="" />`,
  styles: `
    :host {
      position: relative;
      display: inline-grid;
      place-items: center;
      flex: none;
      width: 28px;
      height: 28px;
      overflow: hidden;
      border-radius: 50%;
      background:
        radial-gradient(circle at 50% 50%, #262b45 0 56%, transparent 57%),
        conic-gradient(from 210deg, #f2d698, #be9550, #9a7634, #e6c887, #d9b66f, #f2d698);
      box-shadow: inset 0 1px 1px rgba(255, 255, 255, 0.55), inset 0 -1px 2px rgba(0, 0, 0, 0.35), 0 2px 6px rgba(3, 10, 25, 0.45);
    }
    img { width: 62%; height: auto; display: block; }
    :host::after {
      content: '';
      position: absolute;
      inset: 0;
      background: linear-gradient(115deg, transparent 35%, rgba(255, 255, 255, 0.55) 50%, transparent 65%);
      transform: translateX(-120%);
      pointer-events: none;
    }
    :host(.shine)::after { animation: coin-shine 1.1s ease-out 1; }
    @keyframes coin-shine { to { transform: translateX(120%); } }
    @media (prefers-reduced-motion: reduce) { :host(.shine)::after { animation: none; } }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class Coin {
  readonly shine = input(false);
}
