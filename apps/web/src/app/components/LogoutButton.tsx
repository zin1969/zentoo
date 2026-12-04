"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { apiFetch } from "@/lib/api/apiFetch";
import { getMe } from "@/lib/users/me";

const linkClass = "text-sm text-black/60 underline hover:text-black dark:text-white/60 dark:hover:text-white";

// 画面の上の、ログインしている人の名前とログアウト（M28）。
// 家族で端末を共有したときに、誰の帳簿かを取り違えないよう名前を出す。名前からパスワードの変更へ
export default function LogoutButton() {
  const router = useRouter();
  const [name, setName] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;

    // 名前が取れなくても画面は使えるので、エラーは出さない（期限切れは各画面の読み込みでログインへ戻る）
    getMe()
      .then((me) => {
        if (!cancelled) setName(me.name);
      })
      .catch(() => null);

    return () => {
      cancelled = true;
    };
  }, []);

  const handleClick = async () => {
    await apiFetch("/logout", { method: "POST" }).catch(() => null);
    router.replace("/login");
  };

  return (
    <div className="flex items-center gap-3">
      {name && (
        <Link href="/password" className={linkClass} title="パスワードの変更">
          {name}
        </Link>
      )}
      <button type="button" onClick={handleClick} className={linkClass}>
        ログアウト
      </button>
    </div>
  );
}
