import AppShell from "../components/AppShell";
import AssetAccountsSection from "./components/AssetAccountsSection";
import CreditCardsSection from "./components/CreditCardsSection";
import TagsSection from "./components/TagsSection";
import TwoLevelAccountsSection from "./components/TwoLevelAccountsSection";

// スマホ: 口座 → カード → 費用科目 → 収益科目 → タグ の順に縦に並べる（今までと同じ）。
// PC: 左に口座・カード・タグ、右に費用科目・収益科目を並べる（M32。縦に長くならないように）。
// 左右の入れ物はスマホでは display: contents にして、order で今までの順に並べる
export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">口座・カード・科目・タグの管理</h1>
      <div className="flex flex-col gap-6 lg:grid lg:grid-cols-2 lg:items-start">
        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <div className="order-1 lg:order-none">
            <AssetAccountsSection />
          </div>
          <div className="order-2 lg:order-none">
            <CreditCardsSection />
          </div>
          <div className="order-5 lg:order-none">
            <TagsSection />
          </div>
        </div>
        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <div className="order-3 lg:order-none">
            <TwoLevelAccountsSection kind="expense" />
          </div>
          <div className="order-4 lg:order-none">
            <TwoLevelAccountsSection kind="revenue" />
          </div>
        </div>
      </div>
    </AppShell>
  );
}
