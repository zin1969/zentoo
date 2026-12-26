// 入力した日付（2026/12/26・2026-12-26・2026/1/5・20261226。全角も可）を YYYY-MM-DD にする。日付でなければ null
export function parseDateText(text: string) {
  const normalized = text.normalize("NFKC").trim();
  const match =
    /^([1-9]\d{3})[/-](\d{1,2})[/-](\d{1,2})$/.exec(normalized) ?? /^([1-9]\d{3})(\d{2})(\d{2})$/.exec(normalized);
  if (!match) return null;

  const [year, month, day] = match.slice(1).map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  // 2/30 のような、無い日を除く
  if (date.getUTCMonth() !== month - 1 || date.getUTCDate() !== day) return null;

  return date.toISOString().slice(0, 10);
}
