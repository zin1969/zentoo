// src/app/api/card-installments/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";

export async function GET() {
  return proxyAuthedGet("/card-installments", "card_installments");
}
