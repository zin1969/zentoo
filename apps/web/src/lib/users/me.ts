import { apiFetch } from "@/lib/api/apiFetch";

// ログインしているユーザー（M27）
export type Me = {
  name: string;
  // 管理者なら true（共通の科目を追加・変更・削除できる）
  admin: boolean;
};

export async function getMe() {
  return apiFetch<Me>("/me");
}
