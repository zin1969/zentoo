import type { ReactNode } from "react";
import HomeLink from "./HomeLink";
import LogoutButton from "./LogoutButton";
import SideMenu from "./SideMenu";

type Props = {
  children: ReactNode;
  // 上の左に出すもの。省略すると「← トップ」（PC では左のメニューにトップがあるので出さない）
  headerLeft?: ReactNode;
};

// ログイン後の画面の外枠（M30）。
// スマホ・タブレットの縦向き: 上に「← トップ」と名前・ログアウト、幅は約 450px（今までと同じ）。
// PC の幅（lg 以上）: 左にメニューを常に出し、本文を少し広げる（一覧・入力の画面ごとの見直しは M31・M32）
export default function AppShell({ children, headerLeft }: Props) {
  return (
    <div className="lg:flex">
      <SideMenu />
      <main className="mx-auto flex min-h-screen w-full max-w-md flex-col gap-6 px-4 py-10 lg:max-w-2xl lg:px-8">
        <div className="flex items-center justify-between">
          {headerLeft ?? (
            <span className="lg:invisible">
              <HomeLink />
            </span>
          )}
          <LogoutButton />
        </div>
        {children}
      </main>
    </div>
  );
}
