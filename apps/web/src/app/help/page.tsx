import type { Metadata } from "next";
import { renderHelp } from "@/lib/help/renderHelp";
import HomeLink from "../components/HomeLink";
import SideMenu from "../components/SideMenu";

// ログインしなくても読める（src/proxy.ts）。ビルド時に作る（M48）
export const dynamic = "force-static";

export const metadata: Metadata = {
  title: "使い方 | Zentoo"
};

// 使い方。文章は content/help.md に書く。
// ログインしていない人も見るので、名前とログアウト（ログイン後の外枠 AppShell）は出さない
export default function Page() {
  const { html, sections } = renderHelp();

  return (
    <div className="lg:flex">
      <SideMenu />
      <main className="mx-auto flex min-h-screen w-full min-w-0 max-w-md flex-col gap-6 px-4 py-10 lg:max-w-2xl lg:px-8">
        <span className="lg:invisible">
          <HomeLink />
        </span>
        <h1 className="text-xl font-semibold text-foreground">Zentoo の使い方</h1>
        <nav aria-label="目次" className="rounded-xl border border-black/10 bg-white px-4 py-3 dark:border-white/10 dark:bg-black/20">
          <h2 className="pb-1 text-sm font-semibold text-black/60 dark:text-white/60">目次</h2>
          <ul className="flex flex-col gap-1">
            {sections.map((section) => (
              <li key={section.id}>
                <a href={`#${section.id}`} className="text-sm text-blue-700 underline dark:text-blue-300">
                  {section.title}
                </a>
              </li>
            ))}
          </ul>
        </nav>
        {/* 自分たちで書いた content/help.md だけを HTML にしている */}
        <article className="help-content" dangerouslySetInnerHTML={{ __html: html }} />
      </main>
    </div>
  );
}
