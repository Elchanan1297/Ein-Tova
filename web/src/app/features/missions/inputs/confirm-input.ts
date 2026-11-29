import { ChangeDetectionStrategy, Component, input } from '@angular/core';
import { MissionInputComponent, MissionInputContext } from './mission-input';

/** אישור פשוט: אין מה למלא, רק ללחוץ "סיימתי" */
@Component({
  selector: 'app-confirm-input',
  template: `<p class="hint">עשית את זה? לחצו על "סיימתי".</p>`,
  styleUrl: './inputs.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ConfirmInput implements MissionInputComponent {
  readonly ctx = input.required<MissionInputContext>();
}
