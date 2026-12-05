import AppShell from "../components/AppShell";
import OpeningLiabilityForm from "./components/OpeningLiabilityForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">開始負債登録</h1>
      <p className="text-sm text-black/60 dark:text-white/60">
        開始時点で未払いのカードの残高を登録します。引き落とし日が違う未払いは、日付ごとに分けて登録してください。
      </p>
      <OpeningLiabilityForm />
    </AppShell>
  );
}
