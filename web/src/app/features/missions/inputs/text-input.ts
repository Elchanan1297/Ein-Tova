import { ChangeDetectionStrategy, Component, computed, input } from '@angular/core';
import { MissionInputComponent, MissionInputContext } from './mission-input';

/** טקסט קצר (שורה) או ארוך (ברכה). מונה תווים כשמתקרבים לגבול */
@Component({
  selector: 'app-text-input',
  template: `
    <label class="lbl" for="mi-text">{{ long() ? 'הטקסט שלך' : 'התשובה שלך' }}</label>
    @if (long()) {
      <textarea
        id="mi-text"
        rows="6"
        [attr.maxlength]="max()"
        [value]="ctx().draft().text"
        (input)="set($any($event.target).value)"
      ></textarea>
    } @else {
      <input
        id="mi-text"
        type="text"
        [attr.maxlength]="max()"
        [value]="ctx().draft().text"
        (input)="set($any($event.target).value)"
      />
    }
    <small class="count" [class.near]="left() < 40" aria-live="polite">נשארו {{ left() }} תווים</small>
  `,
  styleUrl: './inputs.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class TextInput implements MissionInputComponent {
  readonly ctx = input.required<MissionInputContext>();
  protected readonly long = computed(() => this.ctx().mission.inputType === 'LongText');
  protected readonly max = computed(() => maxLength(this.ctx()));
  protected readonly left = computed(() => this.max() - this.ctx().draft().text.length);

  protected set(text: string): void {
    this.ctx().draft.update((d) => ({ ...d, text }));
  }
}

export function maxLength(ctx: MissionInputContext): number {
  const cfg = ctx.config.maxLength ?? 1000;
  return ctx.mission.inputType === 'ShortText' ? Math.min(200, cfg) : cfg;
}
