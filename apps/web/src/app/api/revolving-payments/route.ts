// src/app/api/revolving-payments/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// リボ払い（M50）の毎月の引き落としの登録
export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/revolving-payments", "create_revolving_payment");
}
