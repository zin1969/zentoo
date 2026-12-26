// 仕訳一覧の URL（M36）。検索の条件（期間・すべての期間・キーワード・科目・タグ・種類・ページ）を URL のクエリに残し、
// 修正・コピーの画面から戻るときに同じ条件の一覧へ戻れるようにする。
// 最後に開いていた一覧の URL は、タブごとに sessionStorage に覚えておく（メニューの「仕訳一覧」は条件なしで開く）。

export type JournalListQuery = {
  from: string;
  to: string;
  // すべての期間（期間を外す）。期間の値は、画面に出しておくために残す
  all: boolean;
  q: string;
  // 科目は "element_type:account_id"、タグは ID の文字列（未指定は ""）
  account: string;
  tag: string;
  // 仕訳の種類（M57）。未指定は "" か省略
  kind?: string;
  page: number;
};

const STORAGE_KEY = "zentoo:journal-list-url";
const DEFAULT_URL = "/journals";

// 空の条件と 1 ページ目は URL に載せない
export function journalListUrl(query: JournalListQuery): string {
  const params = new URLSearchParams();
  if (query.from) params.set("from", query.from);
  if (query.to) params.set("to", query.to);
  if (query.all) params.set("all", "1");
  if (query.q.trim()) params.set("q", query.q.trim());
  if (query.account) params.set("account", query.account);
  if (query.tag) params.set("tag", query.tag);
  if (query.kind) params.set("kind", query.kind);
  if (query.page > 1) params.set("page", String(query.page));

  const search = params.toString();
  return search ? `${DEFAULT_URL}?${search}` : DEFAULT_URL;
}

// その日の仕訳だけの一覧。登録した直後に、登録した仕訳を確かめるため
export function journalListUrlOfDay(date: string): string {
  return journalListUrl({ from: date, to: date, all: false, q: "", account: "", tag: "", page: 1 });
}

export function rememberJournalListUrl(url: string) {
  try {
    window.sessionStorage.setItem(STORAGE_KEY, url);
  } catch {
    // プライベートブラウズなどで使えないときは、覚えない（戻ると条件なしの一覧になる）
  }
}

// 最後に開いていた仕訳一覧の URL。覚えていなければ条件なしの一覧。ブラウザの中（イベントや useEffect）でだけ呼ぶ
export function lastJournalListUrl(): string {
  try {
    const url = window.sessionStorage.getItem(STORAGE_KEY);
    return url && url.startsWith(`${DEFAULT_URL}`) ? url : DEFAULT_URL;
  } catch {
    return DEFAULT_URL;
  }
}
