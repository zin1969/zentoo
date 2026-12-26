// src/lib/api/translateApiErrors.ts
//
// API の errors（Rails の「項目名 + 英語の文」）を、画面に出す日本語にする。
// 知らない項目・文は、英語を出さずに、確かめてほしいことだけを伝える。

// Rails の項目名（_id は落ちる。先頭だけ大文字）→ 画面の言葉
const LABELS: Record<string, string> = {
  Account: "口座・科目",
  Amount: "金額",
  "Amount apply from": "金額を変える時期",
  "Annual rate": "年率",
  Asset: "口座",
  "Asset account": "口座",
  "Asset type": "口座の種類",
  "Bank account": "引き落とし口座",
  "Billing type": "支払いの決まり方",
  Common: "共通の科目",
  Credits: "支払い",
  "Credit account": "支払い元・入金元",
  "Credit element type": "支払い元・入金元の種類",
  "Credit ids": "支払う後払い",
  "Current password": "今のパスワード",
  "Cutoff day": "締め日",
  Date: "日付",
  "Day of month": "日",
  Debits: "明細",
  "Debit account": "入金先・費用の科目",
  Description: "メモ",
  "Difference account": "差額の科目",
  "Discount unit": "値引きの単位",
  "Discount value": "値引き",
  "Due date": "払う期日",
  "Due day": "支払日",
  "Due days": "支払いまでの日数",
  "Element type": "科目の種類",
  "End date": "終了日",
  "Entered amount": "入力した金額",
  "Excluded tag ids": "除くタグ",
  "Expense account": "費用の科目",
  Fee: "手数料",
  "First payment month": "支払開始の月",
  From: "開始日",
  "From account": "出す元",
  "From type": "出す元の種類",
  "Installment count": "分割の回数",
  "Installment fee": "分割の手数料",
  "Interest expense account": "利息の科目",
  "Interval count": "繰り返しの間隔",
  "Interval unit": "繰り返しの単位",
  "Investment kind": "投資の種類",
  "Item name": "品名",
  "Journal date": "日付",
  Kind: "種類",
  "Late fee": "延滞の手数料",
  "Liability account": "カード・借入",
  Month: "月",
  "Monthly amounts": "月ごとの金額",
  Name: "名前",
  "Opening date": "残りの元金の日付",
  Page: "ページ",
  Parent: "親の科目",
  Password: "パスワード",
  "Payment card": "支払いのカード",
  "Payment count": "支払終了の月",
  "Payment date": "支払日",
  "Payment day": "支払日",
  "Payment method type": "支払い方法",
  "Period type": "予算の期間",
  Principal: "元金",
  Purchases: "買付の明細",
  Q: "検索の言葉",
  "Receivable account": "立替金",
  "Received amount": "受け取った金額",
  "Reserved amount": "取っておくお金",
  "Revenue account": "収入の科目",
  Revolving: "リボ払い",
  "Revolving annual rate": "リボの年率",
  "Revolving method": "リボの支払い方式",
  "Revolving monthly amount": "リボの毎月の額",
  "Scheduled date": "予定日",
  "Securities account": "証券口座",
  "Settled amount": "精算する金額",
  Shares: "株数",
  "Start date": "開始日",
  "Stock account": "銘柄",
  "Store name": "店舗名",
  "Subtotal discount unit": "小計の値引きの単位",
  "Subtotal discount value": "小計の値引き",
  Tag: "タグ",
  "Tag ids": "タグ",
  "Target type": "予算の対象",
  "Tax excluded amount": "税抜きの金額",
  "Tax rate": "税率",
  Terms: "返済条件",
  To: "終了日",
  "To account": "入れる先",
  "Total discount": "値引きの合計",
  "Trade type": "売買の種類",
  Weekday: "曜日",
  Year: "年"
};

// 長い項目名から当てる（「Amount apply from」を「Amount」と読まない）
const NAMES = Object.keys(LABELS).sort((a, b) => b.length - a.length);

const RULES: [RegExp, (label: string, match: RegExpMatchArray) => string][] = [
  [/^can't be blank$/, (label) => `${label}を入れてください。`],
  [/^is too long \(maximum is (\d+) characters?\)$/, (label, m) => `${label}は ${m[1]} 文字以内にしてください。`],
  [
    /^must be an? (?:integer|number) between (\d+) and (\d+)/,
    (label, m) => `${label}は ${Number(m[1]).toLocaleString("ja-JP")}〜${Number(m[2]).toLocaleString("ja-JP")} の数にしてください。`
  ],
  [/^must be a non-negative integer$/, (label) => `${label}は 0 以上の整数にしてください。`],
  [/^must be a date /, (label) => `${label}の日付が正しくありません。`],
  [/^must be a month /, (label) => `${label}の年月が正しくありません。`],
  [/^must not be earlier than from$/, () => "終了日は、開始日以降にしてください。"],
  [/^must be on or after the start date$/, () => "終了日は、開始日以降にしてください。"],
  [/^must differ from the debit account$/, () => "出す元と入れる先は、別のものにしてください。"]
];

function translateOne(message: string): string {
  // 「Debits[0]: Amount must be ...」は、何行目かを付ける
  const line = message.match(/^(Debits|Credits)\[(\d+)\]: (.*)$/);
  if (line) return `${LABELS[line[1]]} ${Number(line[2]) + 1} 行目: ${translateOne(line[3])}`;

  const name = NAMES.find((candidate) => message.startsWith(`${candidate} `));
  if (!name) return "入力の内容が正しくありません。";

  const label = LABELS[name];
  const detail = message.slice(name.length + 1);
  for (const [pattern, text] of RULES) {
    const match = detail.match(pattern);
    if (match) return text(label, match);
  }

  return `${label}の指定が正しくありません。`;
}

export function translateApiErrors(messages: string[]): string[] {
  const translated = messages
    // お買い物登録は「Validation failed: 文, 文」の 1 つの文で届く。文の始まりは大文字
    .flatMap((message) => message.replace(/^Validation failed: /, "").split(/, (?=[A-Z])/))
    .map((message) => (/[ぁ-んァ-ヶ一-龠]/.test(message) ? message : translateOne(message)));

  return [...new Set(translated)];
}
