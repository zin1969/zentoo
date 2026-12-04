"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { MAX_PASSWORD_BYTES, MIN_PASSWORD_LENGTH, changePassword, passwordBytes } from "@/lib/users/password";

const inputClass =
  "rounded-md border border-black/15 px-3 py-2 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";

const passwordRule = `新しいパスワードは ${MIN_PASSWORD_LENGTH} 文字以上にしてください（半角で ${MAX_PASSWORD_BYTES} 文字まで）。`;

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    if (error.data?.error === "invalid_current_password") return "今のパスワードが違います。";
    if (error.status === 429) return "試行回数が多すぎます。しばらくしてから再度お試しください。";
    if (error.data?.errors?.length) return passwordRule;
  }

  return "変更に失敗しました。時間をおいて再度お試しください。";
}

// 本人のパスワードの変更（M28）。新しいパスワードは 2 回入れて、打ち間違いを防ぐ
export default function PasswordForm() {
  const router = useRouter();
  const [currentPassword, setCurrentPassword] = useState("");
  const [password, setPassword] = useState("");
  const [confirmation, setConfirmation] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setDone(false);

    if (password.length < MIN_PASSWORD_LENGTH || passwordBytes(password) > MAX_PASSWORD_BYTES) {
      setError(passwordRule);
      return;
    }

    if (password !== confirmation) {
      setError("新しいパスワード（確認）が一致しません。");
      return;
    }

    setBusy(true);

    try {
      await changePassword(currentPassword, password);
      setCurrentPassword("");
      setPassword("");
      setConfirmation("");
      setDone(true);
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        router.replace("/login");
        return;
      }

      setError(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  const field = (
    id: string,
    label: string,
    value: string,
    onChange: (value: string) => void,
    autoComplete: string
  ) => (
    <div className="flex flex-col gap-1.5">
      <label htmlFor={id} className="text-sm font-medium text-foreground">
        {label}
      </label>
      <input
        id={id}
        type="password"
        autoComplete={autoComplete}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        required
        className={inputClass}
      />
    </div>
  );

  return (
    <form
      onSubmit={handleSubmit}
      className="flex w-full flex-col gap-5 rounded-xl border border-black/10 bg-white p-6 shadow-sm dark:border-white/10 dark:bg-black/20"
    >
      {error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {error}
        </p>
      )}
      {done && (
        <p className="rounded-md bg-green-50 px-3 py-2 text-sm text-green-700 dark:bg-green-900/30 dark:text-green-300">
          パスワードを変えました。次のログインから、新しいパスワードを使ってください。
        </p>
      )}

      {field("current-password", "今のパスワード", currentPassword, setCurrentPassword, "current-password")}
      {field("new-password", "新しいパスワード", password, setPassword, "new-password")}
      {field("new-password-confirmation", "新しいパスワード（確認）", confirmation, setConfirmation, "new-password")}

      <p className="text-xs text-black/50 dark:text-white/50">{passwordRule}</p>

      <button
        type="submit"
        disabled={busy}
        className="mt-2 inline-flex items-center justify-center rounded-md bg-blue-600 px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-blue-700 disabled:cursor-not-allowed disabled:opacity-60"
      >
        {busy ? "変更中..." : "パスワードを変える"}
      </button>
    </form>
  );
}
