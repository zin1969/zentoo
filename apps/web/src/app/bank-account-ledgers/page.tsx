import AppShell from "../components/AppShell";
import BankAccountLedgerView from "./components/BankAccountLedgerView";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// 残高不足の警告（M38・M39）から、口座（?account=ID）と、入れる額・足りなくなる日（&deposit=額&by=YYYY-MM-DD）を指定して開ける
export default async function Page({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const text = (key: string) => (typeof params[key] === "string" ? (params[key] as string) : "");
  const account = /^\d+$/.test(text("account")) ? Number(text("account")) : null;
  const deposit = /^\d+$/.test(text("deposit")) && Number(text("deposit")) > 0 ? Number(text("deposit")) : null;
  const by = /^\d{4}-\d{2}-\d{2}$/.test(text("by")) ? text("by") : undefined;

  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">通帳</h1>
      <BankAccountLedgerView
        initialAccountId={account}
        initialDeposit={account !== null && deposit !== null ? { amount: deposit, deadline: by } : null}
      />
    </AppShell>
  );
}
