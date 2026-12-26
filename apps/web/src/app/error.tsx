"use client";

export default function ErrorPage() {
  return (
    <main className="mx-auto flex min-h-screen w-full max-w-md flex-col gap-4 px-4 py-10">
      <h1 className="text-xl font-semibold text-foreground">画面を表示できませんでした</h1>
      <p className="text-sm text-black/60 dark:text-white/60">時間をおいて、もう一度開いてください。</p>
      <button type="button" onClick={() => window.location.reload()} className="self-start text-sm underline">
        再読み込み
      </button>
    </main>
  );
}
