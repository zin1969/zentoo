// トップの画面と、PC の左のメニューに並べる画面（M30）。
// 使う場面ごとに「登録する」「確かめる」「設定」の見出しで区切る（M45）。最後に「ヘルプ」（M48）
export type MenuItem = { href: string; title: string; description: string };
export type MenuSection = { title: string; items: MenuItem[] };

export const MENU_SECTIONS: MenuSection[] = [
  {
    title: "登録する",
    items: [
      { href: "/quick-entry", title: "かんたん入力", description: "金額と払い方だけで、支出をすぐ登録する。科目はあとで直せる" },
      { href: "/journal-entries", title: "お買い物登録", description: "日々の支出を登録する。ほかの人・会社の分を立て替えたときも、ここで立替金に分ける" },
      { href: "/income-journals", title: "収入登録", description: "給料などの収入を、入金先の口座に登録する" },
      { href: "/recurring-entries", title: "決まった収支", description: "家賃・サブスク・給料・積立など、決まった支払い・収入・振替の今月の分を確かめて登録する" },
      { href: "/transfer-journals", title: "振替", description: "ATM での引き出し・預け入れ、口座間の振替、電子マネーへのチャージ、証券口座への入金、仕事の交通費の立替金への付け替えを登録する" },
      { href: "/fund-purchases", title: "積立（投資信託・iDeCo）", description: "毎月の積立を、ファンドごとの購入金額で一度に登録する" },
      { href: "/settlement-journals", title: "立替金の精算", description: "立て替えた分（友だち・会社）を返してもらったら登録する。金額が違えば差額を支出か収入にする" },
      { href: "/stock-trades", title: "株の売買", description: "現物株の買い・売りを、証券口座（預り金）との間で登録する。売りの損益は自動で計算する" }
    ]
  },
  {
    title: "確かめる",
    items: [
      { href: "/journals", title: "仕訳一覧", description: "登録したものを 1 件ずつ探して、直す・消す・コピーする" },
      { href: "/daily-expenses", title: "支出カレンダー", description: "いつ、いくら使ったかをカレンダーで振り返る。使い過ぎた日が分かる（家賃などの決まった支払いは分けて出す）" },
      { href: "/account-balances", title: "残高", description: "口座・現金・カードの残高を確認する" },
      { href: "/bank-account-ledgers", title: "通帳", description: "預金口座の出入金と、これからの引き落とし予定を確認する" },
      { href: "/card-usages", title: "カードの週ごとの使用額", description: "週ごとに、カードで払った額を引き落とし口座ごと・カードごとに確認する。分割払い・リボ払いの残りも見る" },
      { href: "/pay-later-bills", title: "後払いの請求", description: "請求書で払う後払い（Paidy・NP 後払いなど）の、払う期日と額を確かめて、払ったら登録する" },
      { href: "/loans", title: "ローンの返済", description: "住宅ローン・教育ローンなどの残りと返済の予定を確かめて、毎月の返済を元金と利息に分けて登録する" },
      { href: "/monthly-expenses", title: "月次の収支", description: "月ごとの収入・支出を科目別に、収支と一緒に確認する" },
      { href: "/budgets", title: "予算", description: "科目・タグごとの週・月・年の予算と、使った額・残りを確認する（設定もここから）" },
      { href: "/tag-reports", title: "タグの集計", description: "タグ（目的）ごとの支出を、1 年分の月ごとに確認する" },
      { href: "/stock-holdings", title: "保有株", description: "銘柄ごとの株数・取得額・平均取得単価を確認する" }
    ]
  },
  {
    // 最初に、口座 → カード → 開始残高 の順に進める
    title: "設定",
    items: [
      { href: "/accounts/assets", title: "口座", description: "現金・預金・電子マネー・ポイント・証券・投資・立替金の口座を追加・変更する。種別ごとの残高も見られる" },
      { href: "/accounts/cards", title: "カード", description: "クレジットカードと、締日・支払日・引き落とし口座を追加・変更する。請求書で払う後払いのサービスもここで" },
      { href: "/accounts/categories", title: "科目", description: "費用科目（食費など）と収益科目（給料など）を追加・変更する" },
      { href: "/accounts/tags", title: "タグ", description: "明細に付けたタグ（目的）の名前を整理する" },
      { href: "/asset-opening-journals", title: "開始資産登録", description: "口座・現金の開始残高と、今持っている株（株数と平均取得単価）を登録する" },
      { href: "/liability-opening-journals", title: "開始負債登録", description: "未払いのカードの残高を登録する" }
    ]
  },
  {
    // 使い方はログインしなくても読める（M48）
    title: "ヘルプ",
    items: [
      { href: "/help", title: "使い方", description: "最初にやること、毎日の登録、画面の見方を読む" }
    ]
  }
];
