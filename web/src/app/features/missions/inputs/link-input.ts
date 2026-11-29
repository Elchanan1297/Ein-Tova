import { ChangeDetectionStrategy, Component, input } from '@angular/core';
import { MissionInputComponent, MissionInputContext } from './mission-input';

/** קישור לשיר (YouTube, Spotify ...). רק קישור, בלי הטמעה */
@Component({
  selector: 'app-link-input',
  template: `
    <label class="lbl" for="mi-link">קישור לשיר</label>
    <input
      id="mi-link"
      type="url"
      dir="ltr"
      inputmode="url"
      placeholder="https://"
      maxlength="500"
      [value]="ctx().draft().text"
      (input)="set($any($event.target).value)"
    />
    <small class="count">מעתיקים את הקישור מ־YouTube או מ־Spotify ומדביקים כאן</small>
  `,
  styleUrl: './inputs.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class LinkInput implements MissionInputComponent {
  readonly ctx = input.required<MissionInputContext>();

  protected set(text: string): void {
    this.ctx().draft.update((d) => ({ ...d, text: text.trim() }));
  }
}
