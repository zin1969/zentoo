"use client";

import { useState, type ReactNode } from "react";

export const ACCOUNT_TABS = [
  { key: "asset", label: "口座" },
  { key: "card", label: "カード" },
  { key: "expense", label: "費用科目" },
  { key: "revenue", label: "収益科目" },
  { key: "tag", label: "タグ" }
] as const;

export type AccountTab = (typeof ACCOUNT_TABS)[number]["key"];

export function isAccountTab(value: string): value is AccountTab {
  return ACCOUNT_TABS.some((tab) => tab.key === value);
}

type Props = {
  initialTab: AccountTab;
  sections: Record<AccountTab, ReactNode>;
};

// 管理画面の欄（M43）。
// スマホ（lg 未満）: 上のタブで選んだ 1 つの欄だけを出す。選んだタブは URL の ?tab= に残す。
// PC: タブは出さず、左に口座・カード・タグ、右に費用科目・収益科目を並べる（M32）。
// 選んでいない欄は CSS で隠すだけにして、どの欄も読み込んだままにする（切り替えても入力中の内容が消えない）
export default function AccountsTabs({ initialTab, sections }: Props) {
  const [tab, setTab] = useState<AccountTab>(initialTab);

  function select(next: AccountTab) {
    setTab(next);
    // 戻る・再読み込みで同じタブが開くように、履歴を増やさずに URL を替える
    window.history.replaceState(null, "", next === "asset" ? "/accounts" : `/accounts?tab=${next}`);
  }

  // スマホでは選んだ欄だけ。PC では常に出す
  const pane = (key: AccountTab, order: string) => (
    <div id={`accounts-panel-${key}`} role="tabpanel" className={`${order} lg:order-none ${tab === key ? "" : "hidden lg:block"}`}>
      {sections[key]}
    </div>
  );

  return (
    <>
      <div role="tablist" aria-label="管理する欄" className="-mx-4 flex gap-1 overflow-x-auto border-b border-black/10 px-4 lg:hidden dark:border-white/15">
        {ACCOUNT_TABS.map(({ key, label }) => {
          const selected = tab === key;

          return (
            <button
              key={key}
              type="button"
              role="tab"
              aria-selected={selected}
              aria-controls={`accounts-panel-${key}`}
              onClick={() => select(key)}
              className={`shrink-0 whitespace-nowrap border-b-2 px-3 py-2 text-sm ${
                selected
                  ? "border-foreground font-semibold text-foreground"
                  : "border-transparent text-black/60 dark:text-white/60"
              }`}
            >
              {label}
            </button>
          );
        })}
      </div>

      {/* スマホ: order で口座 → カード → 費用科目 → 収益科目 → タグ。左右の入れ物はスマホでは display: contents */}
      <div className="flex flex-col gap-6 lg:grid lg:grid-cols-2 lg:items-start">
        <div className="contents lg:flex lg:flex-col lg:gap-6">
          {pane("asset", "order-1")}
          {pane("card", "order-2")}
          {pane("tag", "order-5")}
        </div>
        <div className="contents lg:flex lg:flex-col lg:gap-6">
          {pane("expense", "order-3")}
          {pane("revenue", "order-4")}
        </div>
      </div>
    </>
  );
}
