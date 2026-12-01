// src/app/api/fund-purchases/latest/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";

export async function GET() {
  return proxyAuthedGet("/fund-purchases/latest", "fund_purchase_defaults");
}
