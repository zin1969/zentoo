import Link from "next/link";

export default function NotFound() {
  return (
    <main className="mx-auto flex min-h-screen w-full max-w-md flex-col gap-4 px-4 py-10">
      <h1 className="text-xl font-semibold text-foreground">ページが見つかりません</h1>
      <p className="text-sm text-black/60 dark:text-white/60">アドレスが違うか、ページがなくなっています。</p>
      <Link href="/" className="text-sm underline">
        最初の画面へ
      </Link>
    </main>
  );
}
