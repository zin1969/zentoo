// src/app/api/budgets/[id]/periods/route.ts

import { proxyAuthedGet } from "@/lib/rails/proxyAuthedGet";
import { isNumericId } from "@/lib/rails/proxyAuthedWrite";

export async function GET(req: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!isNumericId(id)) return Response.json({ error: "budget_not_found" }, { status: 404 });

  const year = new URL(req.url).searchParams.get("year");
  const query = year ? `?${new URLSearchParams({ year })}` : "";

  return proxyAuthedGet(`/budgets/${id}/periods${query}`, "budget_periods");
}
