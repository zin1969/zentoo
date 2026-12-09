import Link from "next/link";
import AppShell from "../../components/AppShell";
import AssetAccountsSection from "../components/AssetAccountsSection";

// 口座の管理（M45）。口座を作ったら、開始残高を開始資産登録で入れる
export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">口座</h1>
      <AssetAccountsSection />
      <p className="text-sm text-black/60 dark:text-white/60">
        口座を作ったら、今の残高を{" "}
        <Link href="/asset-opening-journals" className="font-medium text-blue-600 underline underline-offset-2 dark:text-blue-400">
          開始資産登録
        </Link>{" "}
        で入れます。
      </p>
    </AppShell>
  );
}
