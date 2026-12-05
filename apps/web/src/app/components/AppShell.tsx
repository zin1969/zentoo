import type { ReactNode } from "react";
import HomeLink from "./HomeLink";
import LogoutButton from "./LogoutButton";
import SideMenu from "./SideMenu";

type Props = {
  children: ReactNode;
  // 上の左に出すもの。省略すると「← トップ」（PC では左のメニューにトップがあるので出さない）
  headerLeft?: ReactNode;
  // PC の幅で本文をどこまで広げるか。wide は表で見る一覧・集計の画面（M31）
  width?: "normal" | "wide";
};

// ログイン後の画面の外枠（M30）。
// スマホ・タブレットの縦向き: 上に「← トップ」と名前・ログアウト、幅は約 450px（今までと同じ）。
// PC の幅（lg 以上）: 左にメニューを常に出し、本文を広げる（入力の画面は約 670px、表で見る一覧・集計の画面は約 1000px）
export default function AppShell({ children, headerLeft, width = "normal" }: Props) {
  return (
    <div className="lg:flex">
      <SideMenu />
      <main
        className={`mx-auto flex min-h-screen w-full min-w-0 max-w-md flex-col gap-6 px-4 py-10 lg:px-8 ${width === "wide" ? "lg:max-w-5xl" : "lg:max-w-2xl"}`}
      >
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
