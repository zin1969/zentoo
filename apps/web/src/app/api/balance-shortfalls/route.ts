// src/app/api/balance-shortfalls/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";

export async function GET() {
  return proxyAuthedGet("/balance-shortfalls", "balance_shortfalls");
}
