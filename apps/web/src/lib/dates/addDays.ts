// 日付（YYYY-MM-DD）の days 日後。日付でなければ ""
export function addDays(date: string, days: number) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date);
  if (!match) return "";

  const result = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]) + days));

  return result.toISOString().slice(0, 10);
}
