// src/app/api/fund-purchases/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/fund-purchases", "create_fund_purchases");
}
