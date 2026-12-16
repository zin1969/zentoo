// src/app/api/card-revolvings/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";

export async function GET() {
  return proxyAuthedGet("/card-revolvings", "card_revolvings");
}
