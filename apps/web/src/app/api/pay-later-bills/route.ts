// src/app/api/pay-later-bills/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";

// 請求書で払う後払い（M52）の請求
export async function GET() {
  return proxyAuthedGet("/pay-later-bills", "pay_later_bills");
}
