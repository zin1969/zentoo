import Link from "next/link";
import AppShell from "../../components/AppShell";
import CreditCardsSection from "../components/CreditCardsSection";
import PayLaterServicesSection from "../components/PayLaterServicesSection";

// カードの管理（M45）と、請求書で払う後払いのサービス（M52）。引き落とし口座は、先に「口座」で作っておく
export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">カード</h1>
      <CreditCardsSection />
      <p className="text-sm text-black/60 dark:text-white/60">
        引き落とし口座は、先に{" "}
        <Link href="/accounts/assets" className="font-medium text-blue-600 underline underline-offset-2 dark:text-blue-400">
          口座
        </Link>{" "}
        で作ります。まだ払っていないカードの残高は{" "}
        <Link href="/liability-opening-journals" className="font-medium text-blue-600 underline underline-offset-2 dark:text-blue-400">
          開始負債登録
        </Link>{" "}
        で入れます。
      </p>
      <PayLaterServicesSection />
    </AppShell>
  );
}
