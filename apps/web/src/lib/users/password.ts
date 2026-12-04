import { apiFetch } from "@/lib/api/apiFetch";

// パスワードの決まり（Rails の Users::UsersService と同じ）。72 は bcrypt の上限（バイト数）
export const MIN_PASSWORD_LENGTH = 8;
export const MAX_PASSWORD_BYTES = 72;

export function passwordBytes(password: string) {
  return new TextEncoder().encode(password).length;
}

// 本人のパスワードを変える（M28）
export async function changePassword(currentPassword: string, password: string) {
  return apiFetch<{ next_token: string }>("/password", {
    method: "PUT",
    body: { current_password: currentPassword, password }
  });
}
