import AppShell from "../components/AppShell";
import BankAccountLedgerView from "./components/BankAccountLedgerView";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// 残高不足の警告（M38）から、口座（?account=ID）を指定して開ける
export default async function Page({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const account = typeof params.account === "string" && /^\d+$/.test(params.account) ? Number(params.account) : null;

  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">通帳</h1>
      <BankAccountLedgerView initialAccountId={account} />
    </AppShell>
  );
}
