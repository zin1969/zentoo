// src/app/api/card-set-asides/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/card-set-asides", "create_card_set_aside");
}
