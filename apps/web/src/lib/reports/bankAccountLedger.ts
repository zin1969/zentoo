import { apiFetch } from "@/lib/api/apiFetch";

export type LedgerItem = {
  journal_id: number;
  journal_date: string;
  store_name: string | null;
  // そのカードで払った額
  amount: number;
};

export type LedgerEntry = {
  // carried_over: 繰越（1 行目）、journal: 1 つの仕訳、card_payment: 同じ日・同じカードの引き落としのまとめ、
  // recurring: 決まった収支でまだ登録していない今日以降の予定（M40。金額は目安）、
  // revolving: リボ払いのまだ登録していない回の予定（M51。見込みの元金 + 利息。引き落とし日を過ぎた回は今日の日付）、
  // loan: ローンのまだ登録していない返済の予定（M55。返済日を過ぎた回は今日の日付）
  row_type: "carried_over" | "journal" | "card_payment" | "recurring" | "revolving" | "loan";
  date: string;
  description: string | null;
  deposit: number;
  withdrawal: number;
  balance: number;
  // 今日より後の、まだ引き落とされていない予定
  scheduled: boolean;
  card_account_id: number | null;
  journal_ids: number[];
  // 決まった収支の予定の行の、決まった収支の ID。それ以外は null
  recurring_entry_id: number | null;
  // ローンの予定の行の、ローンの ID。それ以外は null
  loan_id: number | null;
  // リボ・ローンの予定の行の、本来の引き落とし日と、それを過ぎて未登録か（今日の日付で入れている）。それ以外は null・false
  planned_date: string | null;
  overdue: boolean;
  // カードの行の、元のお買い物の内訳
  items: LedgerItem[];
};

export type BankAccountLedger = {
  account: { id: number; name: string };
  from: string;
  to: string;
  today: string;
  entries: LedgerEntry[];
};

// from・to を省略すると、Rails が既定の期間（先月の初め〜「最後の予定日」と「来月末」の遅いほう）で返す
export async function getBankAccountLedger(accountId: number, { from, to }: { from?: string; to?: string } = {}) {
  const params = new URLSearchParams();

  if (from) params.set("from", from);
  if (to) params.set("to", to);

  const query = params.toString();

  return apiFetch<BankAccountLedger>(`/bank-account-ledgers/${accountId}${query ? `?${query}` : ""}`);
}
