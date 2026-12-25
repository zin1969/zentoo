// src/app/api/loans/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";
import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// ローン（M54）の残りと返済の予定
export async function GET() {
  return proxyAuthedGet("/loans", "loans");
}

export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/loans", "create_loan");
}
