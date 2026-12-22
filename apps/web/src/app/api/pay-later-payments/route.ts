// src/app/api/pay-later-payments/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// 請求書で払う後払い（M52）の、請求を払った登録
export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/pay-later-payments", "create_pay_later_payment");
}
