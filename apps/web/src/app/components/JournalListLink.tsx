"use client";

import { useSyncExternalStore, type ReactNode } from "react";
import Link from "next/link";
import { lastJournalListUrl } from "@/lib/journals/journalListUrl";

// sessionStorage の変化は待たない（このリンクを出している間に、一覧の条件は変わらない）
const subscribe = () => () => {};
const serverUrl = () => "/journals";

// 仕訳一覧へ戻るリンク。最後に開いていた一覧の条件（期間・キーワードなど）で戻る（M36）。
// sessionStorage はサーバーで描画するときに読めないので、サーバーでは条件なしの一覧にする
export default function JournalListLink({ className, children }: { className?: string; children: ReactNode }) {
  const href = useSyncExternalStore(subscribe, lastJournalListUrl, serverUrl);

  return (
    <Link href={href} className={className}>
      {children}
    </Link>
  );
}
