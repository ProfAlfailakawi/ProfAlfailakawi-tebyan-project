/* «اليوم» on the home page: one sentence about the most useful thing right now.
   If the visitor has an unfinished question we offer to continue it; otherwise one
   door of the arcade is suggested for the day (stable for the whole local day). */

export const TODAY_DOORS = [
  "qawlfasl",
  "ask",
  "decisionroom",
  "concepts",
  "roadmap",
  "council",
  "story",
] as const;

export function dayIndex(date: Date): number {
  const start = new Date(date.getFullYear(), 0, 0);
  const diff = date.getTime() - start.getTime() + (start.getTimezoneOffset() - date.getTimezoneOffset()) * 60000;
  return Math.floor(diff / 86400000);
}

export function pickTodayDoor(date: Date, available: readonly string[]): string | null {
  const pool = TODAY_DOORS.filter((id) => available.includes(id));
  if (!pool.length) return null;
  return pool[dayIndex(date) % pool.length];
}
