import { apiFetch } from "@/lib/api/apiFetch";

export type AvailableMoney = {
  today: string;
  // 次の給料日。分からなければ null（期間は月末まで）
  payday: string | null;
  // 期間の終わり（給料日の前日か、今月末）と、今日を含む日数
  end_date: string;
  days: number;
  // 使えるお金。マイナスは足りない額
  available: number;
  // 1 日あたり（円未満は切り捨て）。足りないときは null
  per_day: number | null;
  // すぐ使えるお金（現金・預金・電子マネー）。口座ごとに、期間の終わりの残高から取り置き額（M47）を除く。
  // total は取り置きを除いた額、balance_total・reserved_total は残高と取り置き額の合計
  spendable: {
    total: number;
    balance_total: number;
    reserved_total: number;
    accounts: {
      id: number;
      name: string;
      asset_type: "cash" | "deposit" | "e_money";
      balance: number;
      reserved: number;
      // 使える額（balance − reserved）。マイナスは取り置きに手を付けている
      available: number;
    }[];
  };
  // 取り置きに手を付けている口座と、手を付けた額（M47）
  reserve_shortfalls: { id: number; name: string; amount: number }[];
  // 未払いのカード。分割払い（M49）の、期間の終わりの日より後に引き落とされる元金は引かない。
  // balance は未払いの全部、installments_later はそのうち期間の後の分割の元金、amount は使えるお金から引く額
  cards: {
    total: number;
    installments_later_total: number;
    // リボ払い（M51）の、期間の後に払う予定の元金（引かない）と、期間の中の予定の利息（足す）
    revolving_later_total: number;
    revolving_interest_total: number;
    accounts: {
      id: number;
      name: string;
      balance: number;
      installments_later: number;
      revolving_later: number;
      revolving_interest: number;
      amount: number;
    }[];
  };
  // まだ登録していない決まった収支のうち、すぐ使えるお金を動かすもの。total は出金 − 入金
  recurring: {
    total: number;
    items: { recurring_entry_id: number; name: string; date: string; deposit: number; withdrawal: number; card: boolean }[];
  };
  // 請求書の後払い（M52）の、期間の終わりまでに期日が来る、まだ払っていない請求（過ぎたものを含む）
  pay_later: {
    total: number;
    items: {
      service: { id: number; name: string };
      due_date: string;
      amount: number;
      status: "overdue" | "soon" | "later";
    }[];
  };
  // ローン（M55）の、期間の終わりまでの、まだ登録していない返済（返済日を過ぎたものを含む）。残りの元金は引かない
  loans: {
    total: number;
    items: { loan_id: number; name: string; date: string; amount: number; overdue: boolean }[];
  };
  // 今日のふだんの支出（決まった収支から登録した仕訳は入れない。M46）
  today_spent: number;
  // 使うペース（M42）。前の給料日（無ければ今月の 1 日）から昨日までが 3 日未満か、支出が無ければ null
  pace: {
    start_date: string;
    days: number;
    // その間の支出（決まった収支から登録した仕訳は入れない）と、1 日あたり
    spent: number;
    per_day: number;
    // このペースで使えるお金が無くなる日。給料日まで持つか、すでに足りなければ null
    run_out_date: string | null;
  } | null;
};

// 次の給料日まで、本当に使えるお金（M41）
export async function getAvailableMoney() {
  return apiFetch<AvailableMoney>("/available-money");
}
