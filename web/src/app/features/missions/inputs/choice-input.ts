import { ChangeDetectionStrategy, Component, computed, input } from '@angular/core';
import { MissionInputComponent, MissionInputContext } from './mission-input';

/** בחירה אחת מכמה אפשרויות (כפתורים גדולים) */
@Component({
  selector: 'app-choice-input',
  template: `
    <div class="choices" role="radiogroup" aria-label="בחירה">
      @for (c of choices(); track c) {
        <button
          type="button"
          role="radio"
          class="b choice lg press"
          [attr.aria-checked]="ctx().draft().text === c"
          (click)="pick(c)"
        >
          {{ c }}
        </button>
      }
    </div>
  `,
  styleUrl: './inputs.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ChoiceInput implements MissionInputComponent {
  readonly ctx = input.required<MissionInputContext>();
  protected readonly choices = computed(() => this.ctx().config.choices ?? []);

  protected pick(text: string): void {
    this.ctx().draft.update((d) => ({ ...d, text }));
  }
}
