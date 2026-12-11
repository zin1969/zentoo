import Link from "next/link";
import LoginForm from "./components/LoginForm";

export default function Page() {
  return (
    <main className="mx-auto flex min-h-screen w-full max-w-md flex-col gap-6 px-4 py-10">
      <h1 className="text-xl font-semibold text-foreground">ログイン</h1>
      <LoginForm />
      {/* 使い方はログインしなくても読める（M48） */}
      <Link
        href="/help"
        className="text-sm text-black/60 underline hover:text-black dark:text-white/60 dark:hover:text-white"
      >
        Zentoo の使い方
      </Link>
    </main>
  );
}
