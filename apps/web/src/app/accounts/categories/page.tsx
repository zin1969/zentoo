import AppShell from "../../components/AppShell";
import CategoryTabs from "../components/CategoryTabs";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// 科目の管理（M45）。スマホは費用科目・収益科目のタブ（?tab=expense・revenue。無いか不正なら費用科目）、PC は 2 列
export default async function Page({ searchParams }: { searchParams: SearchParams }) {
  const { tab } = await searchParams;
  const initialTab = tab === "revenue" ? "revenue" : "expense";

  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">科目</h1>
      {/* key: 別のタブの URL（リンク）で開き直したときに、選んだタブを替える */}
      <CategoryTabs key={initialTab} initialTab={initialTab} />
    </AppShell>
  );
}
