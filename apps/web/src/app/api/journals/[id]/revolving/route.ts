// src/app/api/journals/[id]/revolving/route.ts

import { isNumericId, proxyAuthedWrite } from "@/lib/rails/proxyAuthedWrite";

type Context = { params: Promise<{ id: string }> };

// あとからリボ（M50）。1 回払いのカード払いをリボにする・1 回払いに戻す
export async function PUT(req: Request, { params }: Context) {
  const { id } = await params;
  if (!isNumericId(id)) return Response.json({ error: "journal_not_found" }, { status: 404 });

  return proxyAuthedWrite(req, "PUT", `/journals/${id}/revolving`, "set_journal_revolving");
}
