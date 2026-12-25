// src/app/api/loan-payments/route.ts

import { proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

// ローン（M54）の毎月の返済の登録
export async function POST(req: Request) {
  return proxyAuthedWrite(req, "POST", "/loan-payments", "create_loan_payment");
}
