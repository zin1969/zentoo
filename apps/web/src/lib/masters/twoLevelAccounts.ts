import { apiFetch } from "@/lib/api/apiFetch";

// 親子 2 階層の科目（費用科目・収益科目）。全員の共通の科目と、自分だけの科目がある
export type TwoLevelAccount = {
  id: number;
  name: string;
  // 親の科目の ID（トップレベルの科目は null）
  parent_id: number | null;
  // 全員の共通の科目なら true（変えられるのは管理者だけ）、自分だけの科目なら false
  common: boolean;
  // 仕訳で使われている。削除と親の付け替えができない
  in_use: boolean;
  // 子科目がある（他の人の自分だけの子科目も含む）。削除できない
  has_children: boolean;
};

export type TwoLevelAccountInput = {
  name: string;
  parent_id: number | null;
  // true なら共通の科目、false なら自分だけの科目。変更で切り替えられるのは管理者だけ
  common?: boolean;
};

export type TwoLevelAccountsApi = {
  list: () => Promise<TwoLevelAccount[]>;
  create: (input: TwoLevelAccountInput) => Promise<unknown>;
  update: (id: number, input: TwoLevelAccountInput) => Promise<unknown>;
  remove: (id: number) => Promise<void>;
};

// path は BFF のパス（例: "/accounts/expense-accounts"）
export function twoLevelAccountsApi(path: string): TwoLevelAccountsApi {
  return {
    list: () => apiFetch<TwoLevelAccount[]>(path),
    create: (input) => apiFetch<{ id: number }>(path, { method: "POST", body: input }),
    update: (id, input) => apiFetch<{ id: number }>(`${path}/${id}`, { method: "PUT", body: input }),
    remove: async (id) => {
      await apiFetch<null>(`${path}/${id}`, { method: "DELETE" });
    }
  };
}
