import AppShell from "../components/AppShell";
import OpeningAssetForm from "./components/OpeningAssetForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">開始資産登録</h1>
      <OpeningAssetForm />
    </AppShell>
  );
}
