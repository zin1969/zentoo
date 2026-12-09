import AppShell from "../components/AppShell";
import AccountsTabs, { isAccountTab } from "./components/AccountsTabs";
import AssetAccountsSection from "./components/AssetAccountsSection";
import CreditCardsSection from "./components/CreditCardsSection";
import TagsSection from "./components/TagsSection";
import TwoLevelAccountsSection from "./components/TwoLevelAccountsSection";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// スマホ: 上のタブ（?tab=asset・card・expense・revenue・tag）で 1 つの欄だけを出す（M43）。無いか不正なら口座。
// PC: 左に口座・カード・タグ、右に費用科目・収益科目を並べる（M32。縦に長くならないように）
export default async function Page({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const tab = typeof params.tab === "string" && isAccountTab(params.tab) ? params.tab : "asset";

  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">口座・カード・科目・タグの管理</h1>
      {/* key: 別のタブの URL（リンク）で開き直したときに、選んだタブを替える */}
      <AccountsTabs
        key={tab}
        initialTab={tab}
        sections={{
          asset: <AssetAccountsSection />,
          card: <CreditCardsSection />,
          expense: <TwoLevelAccountsSection kind="expense" />,
          revenue: <TwoLevelAccountsSection kind="revenue" />,
          tag: <TagsSection />
        }}
      />
    </AppShell>
  );
}
