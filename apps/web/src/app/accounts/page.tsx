import { redirect } from "next/navigation";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// 古い /accounts?tab=（M43）の転送先。無いか不正なら口座
const REDIRECTS = new Map<string, string>([
  ["card", "/accounts/cards"],
  ["expense", "/accounts/categories"],
  ["revenue", "/accounts/categories?tab=revenue"],
  ["tag", "/accounts/tags"]
]);

// 管理画面は、口座・カード・科目・タグの 4 つの画面に分けた（M45）。
// 古い /accounts のブックマーク・リンクは、それぞれの画面へ転送する
export default async function Page({ searchParams }: { searchParams: SearchParams }) {
  const { tab } = await searchParams;

  redirect((typeof tab === "string" && REDIRECTS.get(tab)) || "/accounts/assets");
}
