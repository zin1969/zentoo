// src/app/api/password/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// パスワードの変更（M28）
export async function PUT(req: Request) {
  return proxyAuthedWrite(req, "PUT", "/password", "change_password");
}
