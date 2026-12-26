// src/app/api/uncategorized-expenses/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";

export async function GET() {
  return proxyAuthedGet("/uncategorized-expenses", "uncategorized_expenses");
}
