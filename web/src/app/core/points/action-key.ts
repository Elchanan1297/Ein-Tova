/** מפתח חד־פעמי לפעולה (קנייה, מתנה). אותו מפתח בניסיון חוזר = אותה פעולה בשרת */
export function newActionKey(): string {
  return typeof crypto !== 'undefined' && 'randomUUID' in crypto
    ? crypto.randomUUID()
    : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;
}
