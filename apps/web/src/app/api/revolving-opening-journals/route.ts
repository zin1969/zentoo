// src/app/api/revolving-opening-journals/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// リボ払い（M50）の開始残高の登録
export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/revolving-opening-journals", "create_opening_revolving_journal");
}
