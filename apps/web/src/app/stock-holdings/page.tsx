import Link from "next/link";
import AppShell from "../components/AppShell";
import StockHoldings from "./components/StockHoldings";

export default function Page() {
  return (
    <AppShell width="wide">
      <div className="flex items-baseline justify-between">
        <h1 className="text-xl font-semibold text-foreground">保有株</h1>
        <Link href="/stock-trades" className="text-sm text-blue-600 underline dark:text-blue-400">
          売買を登録
        </Link>
      </div>
      <StockHoldings />
    </AppShell>
  );
}
