// レシートの値引きの計算（M35）。
// 値引きは 3 つの段階で入れる: 明細ごとの値引き（割引 20% など）、小計からの値引き（税の前。アプリクーポン 5% など）、
// 合計からの値引き（税の後。金額クーポンなど）。小計・合計からの値引きは、明細の金額の比で各明細に割り振る。
// 値引きそのものは保存しない（登録する明細の金額は、値引きのあとの額）。

export type DiscountUnit = "yen" | "percent";

// 値引きの額。空なら 0。数値でない・% が 100 を超えるときは null。% は端数を切り上げる（家族のお店のレシートに合わせる）
export function discountAmount(base: number, value: string, unit: DiscountUnit): number | null {
  const raw = value.trim();
  if (raw === "") return 0;
  if (!/^\d+$/.test(raw)) return null;

  const number = Number(raw);
  if (unit === "yen") return number;
  if (number > 100) return null;

  return Math.ceil((base * number) / 100);
}

export type ShareLine = {
  key: string;
  amount: number;
};

// total を、明細の金額の比で割り振る。割り切れない端数は、金額のいちばん大きい明細に足す（消費税の割り振りと同じ）
export function allocate(lines: ShareLine[], total: number): Map<string, number> {
  const sum = lines.reduce((acc, line) => acc + line.amount, 0);
  const shares = lines.map((line) => (sum > 0 ? Math.floor((total * line.amount) / sum) : 0));
  const remainder = total - shares.reduce((acc, share) => acc + share, 0);
  const largest = lines.reduce((best, line, index) => (line.amount > lines[best].amount ? index : best), 0);

  return new Map(lines.map((line, index) => [line.key, shares[index] + (index === largest ? remainder : 0)]));
}

// 明細の金額から、割り振った値引きを引く
export function subtractShares(lines: ShareLine[], total: number): Map<string, number> {
  const shares = allocate(lines, total);

  return new Map(lines.map((line) => [line.key, line.amount - (shares.get(line.key) ?? 0)]));
}
