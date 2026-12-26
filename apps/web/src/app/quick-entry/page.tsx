import AppShell from "../components/AppShell";
import QuickEntryForm from "./components/QuickEntryForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">かんたん入力</h1>
      <QuickEntryForm />
    </AppShell>
  );
}
