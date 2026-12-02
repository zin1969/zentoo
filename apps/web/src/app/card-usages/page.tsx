import HomeLink from "../components/HomeLink";
import LogoutButton from "../components/LogoutButton";
import CardUsageView from "./components/CardUsageView";

export default function Page() {
  return (
    <main className="mx-auto flex min-h-screen w-full max-w-md flex-col gap-6 px-4 py-10">
      <div className="flex items-center justify-between">
        <HomeLink />
        <LogoutButton />
      </div>
      <h1 className="text-xl font-semibold text-foreground">カードの使用額と取り分け</h1>
      <CardUsageView />
    </main>
  );
}
