// src/app/api/accounts/pay-later-services/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";
import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// 請求書で払う後払いのサービス（M52）
export async function GET() {
  return proxyAuthedGet("/pay-later-services", "pay_later_services");
}

export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/pay-later-services", "create_pay_later_service");
}
