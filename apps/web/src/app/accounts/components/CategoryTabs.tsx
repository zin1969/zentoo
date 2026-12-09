"use client";

import { useState } from "react";
import TwoLevelAccountsSection from "./TwoLevelAccountsSection";

export type CategoryTab = "expense" | "revenue";

const TABS: { key: CategoryTab; label: string }[] = [
  { key: "expense", label: "費用科目" },
  { key: "revenue", label: "収益科目" }
];

// 科目の画面（M45）。
// スマホ（lg 未満）: 上のタブで費用科目か収益科目の 1 つだけを出す（M43）。選んだタブは URL の ?tab= に残す。
// PC: タブは出さず、費用科目と収益科目を 2 列に並べる。
// 選んでいない欄は CSS で隠すだけにして、どちらも読み込んだままにする（切り替えても入力中の内容が消えない）
export default function CategoryTabs({ initialTab }: { initialTab: CategoryTab }) {
  const [tab, setTab] = useState<CategoryTab>(initialTab);

  function select(next: CategoryTab) {
    setTab(next);
    // 戻る・再読み込みで同じタブが開くように、履歴を増やさずに URL を替える
    window.history.replaceState(null, "", next === "expense" ? "/accounts/categories" : `/accounts/categories?tab=${next}`);
  }

  return (
    <>
      <div role="tablist" aria-label="科目の種類" className="-mx-4 flex gap-1 border-b border-black/10 px-4 lg:hidden dark:border-white/15">
        {TABS.map(({ key, label }) => {
          const selected = tab === key;

          return (
            <button
              key={key}
              type="button"
              role="tab"
              aria-selected={selected}
              aria-controls={`categories-panel-${key}`}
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

      <div className="flex flex-col gap-6 lg:grid lg:grid-cols-2 lg:items-start">
        {TABS.map(({ key }) => (
          <div key={key} id={`categories-panel-${key}`} role="tabpanel" className={tab === key ? "" : "hidden lg:block"}>
            <TwoLevelAccountsSection kind={key} />
          </div>
        ))}
      </div>
    </>
  );
}
