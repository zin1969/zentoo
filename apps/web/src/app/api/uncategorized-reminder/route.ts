// src/app/api/uncategorized-reminder/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// ホームの「未分類の支出」の案内を、本人の画面から消す・戻す
export async function PUT(req: Request) {
  return proxyAuthedWrite(req, "PUT", "/uncategorized-reminder", "update_uncategorized_reminder");
}
