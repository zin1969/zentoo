import AppShell from "../components/AppShell";
import PasswordForm from "./components/PasswordForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">パスワードの変更</h1>
      <PasswordForm />
    </AppShell>
  );
}
