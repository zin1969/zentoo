import AppShell from "../components/AppShell";
import JournalList from "./components/JournalList";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// 予算の画面などから、期間・科目（"element_type:account_id"）・タグ・種類を指定して開ける（初期の条件として使う）。
// 一覧は検索の条件を URL に書き戻すので（M36）、修正の画面から戻ったときも、キーワード・すべての期間・ページを含めて同じ条件で開く
export default async function Page({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const text = (key: string) => (typeof params[key] === "string" ? (params[key] as string) : "");

  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">仕訳一覧</h1>
      <JournalList
        initial={{
          from: text("from"),
          to: text("to"),
          all: text("all") === "1",
          q: text("q"),
          accountKey: text("account"),
          tagId: text("tag"),
          kind: text("kind"),
          page: text("page")
        }}
      />
    </AppShell>
  );
}
