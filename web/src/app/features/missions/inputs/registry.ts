import { AudioInput } from './audio-input';
import { ChoiceInput } from './choice-input';
import { ConfirmInput } from './confirm-input';
import { ImageInput } from './image-input';
import { LinkInput } from './link-input';
import { MissionInputRegistry } from './mission-input';
import { TextInput } from './text-input';

/** סוג קלט → רכיב. סוג חדש = רכיב חדש ושורה כאן (ובשרת: fn_MissionInputError) */
export const MISSION_INPUTS: MissionInputRegistry = {
  ShortText: TextInput,
  LongText: TextInput,
  SongLink: LinkInput,
  Choice: ChoiceInput,
  SimpleConfirm: ConfirmInput,
  Image: ImageInput,
  Audio: AudioInput,
};
