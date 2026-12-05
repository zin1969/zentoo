import Link from "next/link";
import AppShell from "../components/AppShell";
import StockTradeForm from "./components/StockTradeForm";

export default function Page() {
  return (
    <AppShell>
      <div className="flex items-baseline justify-between">
        <h1 className="text-xl font-semibold text-foreground">株の売買</h1>
        <Link href="/stock-holdings" className="text-sm text-blue-600 underline dark:text-blue-400">
          保有株を見る
        </Link>
      </div>
      <StockTradeForm />
    </AppShell>
  );
}
