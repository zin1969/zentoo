import { calculateTax } from "./consumptionTax";

// レシートの値引きの計算（M35）。
// 値引きは 3 つの段階で入れる: 明細ごとの値引き（割引 20% など）、小計からの値引き（税の前。アプリクーポン 5% など）、
// 合計からの値引き（税の後。金額クーポンなど）。小計・合計からの値引きは、明細の金額の比で各明細に割り振る。
// 登録する明細の金額は値引きのあとの額。入れた値引きと値引きの前の金額は、修正・コピーで開くための記録として保存する（M37）。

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

export type ReceiptLine = {
  key: string;
  // 明細に入れた金額（値引きの前。外税のときは税抜）
  price: number;
  discount: string;
  discountUnit: DiscountUnit;
  // 外税のときの税率。数値になっていなければ null
  taxRate: number | null;
};

export type ReceiptInput = {
  lines: ReceiptLine[];
  // 外税（税抜）のレシートか
  excluded: boolean;
  subtotalDiscount: string;
  subtotalDiscountUnit: DiscountUnit;
  // 合計からの値引き（税の後。外税のときだけ。円）
  totalDiscount: string;
  // 税率ごとに手で直した消費税
  taxOverrides: Map<number, number>;
};

// レシートの明細の金額を、次の順に計算する（M35）。登録する画面と、保存した値引きから修正の画面を開くとき（M37）の両方で使う:
// 1. 明細ごとの値引きを引く  2. 小計からの値引きを明細の比で割り振って引く（ここまでが外税なら税抜の金額）
// 3. 外税なら税率ごとに消費税を足す  4. 合計からの値引き（外税のときだけ）を明細の比で割り振って引く
export function computeReceipt(input: ReceiptInput) {
  const { lines, excluded } = input;
  const lineDiscounts = new Map(
    lines.map((line) => [line.key, discountAmount(line.price, line.discount, line.discountUnit)])
  );
  const netLines = lines.map((line) => ({
    key: line.key,
    amount: Math.max(line.price - (lineDiscounts.get(line.key) ?? 0), 0)
  }));
  const netTotal = netLines.reduce((sum, line) => sum + line.amount, 0);
  const subtotalDiscountValue = discountAmount(netTotal, input.subtotalDiscount, input.subtotalDiscountUnit);
  const baseAmounts = subtractShares(netLines, Math.min(subtotalDiscountValue ?? 0, netTotal));

  // 税抜（外税）のとき: 税率ごとに消費税を計算して、明細を税込の金額にする
  const taxResult = calculateTax(
    lines.flatMap((line) =>
      line.taxRate === null
        ? []
        : [{ key: line.key, taxExcludedAmount: baseAmounts.get(line.key) ?? 0, taxRate: line.taxRate }]
    ),
    input.taxOverrides
  );

  const taxedAmounts = excluded ? taxResult.amounts : baseAmounts;
  const taxedLines = lines.map((line) => ({ key: line.key, amount: taxedAmounts.get(line.key) ?? 0 }));
  const taxedTotal = taxedLines.reduce((sum, line) => sum + line.amount, 0);
  const totalDiscountValue = excluded ? discountAmount(taxedTotal, input.totalDiscount, "yen") : 0;
  // 登録する明細の金額（税込・値引きのあと）
  const finalAmounts = subtractShares(taxedLines, Math.min(totalDiscountValue ?? 0, taxedTotal));

  return {
    lineDiscounts,
    netTotal,
    subtotalDiscountValue,
    baseAmounts,
    taxResult,
    taxedTotal,
    totalDiscountValue,
    finalAmounts
  };
}
