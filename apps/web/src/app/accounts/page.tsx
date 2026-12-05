import AppShell from "../components/AppShell";
import AssetAccountsSection from "./components/AssetAccountsSection";
import CreditCardsSection from "./components/CreditCardsSection";
import TagsSection from "./components/TagsSection";
import TwoLevelAccountsSection from "./components/TwoLevelAccountsSection";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">口座・カード・科目・タグの管理</h1>
      <AssetAccountsSection />
      <CreditCardsSection />
      <TwoLevelAccountsSection kind="expense" />
      <TwoLevelAccountsSection kind="revenue" />
      <TagsSection />
    </AppShell>
  );
}
