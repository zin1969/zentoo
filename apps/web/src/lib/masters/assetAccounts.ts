import { apiFetch } from "@/lib/api/apiFetch";

export type AssetAccount = {
  id: number;
  name: string;
  element_type: number;
  // 口座の種別（1: 現金、2: 預金、3: 電子マネー、4: 証券口座、5: 投資、6: 立替金、7: ポイント）。支払い方法の種別と同じ値
  payment_method_type: number;
  // 種別「投資」の区分（1: 株式、2: 投資信託・年金）。それ以外の種別は null
  investment_kind: number | null;
  // 取り置き額（M47）。使えるお金の計算で残高から除く。現金・預金・電子マネー以外は 0
  reserved_amount: number;
  // 仕訳で使われているか、カードの引き落とし口座になっている。削除と種別の変更ができない
  in_use: boolean;
};

export const ASSET_TYPES = [
  { value: 1, label: "現金" },
  { value: 2, label: "預金" },
  { value: 3, label: "電子マネー" },
  // 並びは画面の表示順（値の順ではない）。ポイントは電子マネーの次に出す
  { value: 7, label: "ポイント" },
  { value: 4, label: "証券口座（預り金）" },
  { value: 5, label: "投資（iDeCo・NISA・株式など）" },
  { value: 6, label: "立替金（立て替えた相手ごと）" }
] as const;

export const INVESTMENT_ASSET_TYPE = 5;

// 投資の区分。株式は株数で管理し（株の売買・保有株）、投資信託・年金は購入金額だけで管理する（積立）
export const INVESTMENT_KIND_STOCK = 1;
export const INVESTMENT_KIND_FUND = 2;

export const INVESTMENT_KINDS = [
  { value: INVESTMENT_KIND_STOCK, label: "株式" },
  { value: INVESTMENT_KIND_FUND, label: "投資信託・年金" }
] as const;

export function isStockAccount(account: AssetAccount) {
  return account.payment_method_type === INVESTMENT_ASSET_TYPE && account.investment_kind === INVESTMENT_KIND_STOCK;
}

export function isFundAccount(account: AssetAccount) {
  return account.payment_method_type === INVESTMENT_ASSET_TYPE && account.investment_kind === INVESTMENT_KIND_FUND;
}

// 立替金。お買い物で立て替えた分・振替で入れた分を残し、返してもらったら精算の画面で登録する
export const RECEIVABLE_ASSET_TYPE = 6;

// ポイント（お店・サービスのポイント。1 ポイント = 1 円）。お買い物で払う・もらう、振替で電子マネーへ移す
export const POINT_ASSET_TYPE = 7;

// お金の出し入れに使う口座の種別（立替金を除く）。立替金から出すのは精算だけ
export const NON_RECEIVABLE_ASSET_TYPES = ASSET_TYPES.filter((type) => type.value !== RECEIVABLE_ASSET_TYPE);

// 決まった支払いの支払い方法に使える口座の種別（現金・預金・電子マネー）。証券口座・投資は振替と収入でだけ使う
export const PAYMENT_ASSET_TYPES = ASSET_TYPES.filter((type) => type.value <= 3);

// 取り置き額（M47）を持てる種別（現金・預金・電子マネー）。使えるお金に入る種別と同じ
export function isReservableType(assetType: number) {
  return assetType >= 1 && assetType <= 3;
}

export type AssetAccountInput = {
  name: string;
  asset_type: number;
  // 種別「投資」のときだけ使う（それ以外は無視される）
  investment_kind?: number | null;
  // 取り置き額（M47）。現金・預金・電子マネーのときだけ使う（それ以外は 0 になる）
  reserved_amount?: number;
};

export async function getAssetAccounts() {
  return apiFetch<AssetAccount[]>("/accounts/asset-accounts");
}

export async function createAssetAccount(input: AssetAccountInput) {
  return apiFetch<{ id: number }>("/accounts/asset-accounts", { method: "POST", body: input });
}

export async function updateAssetAccount(id: number, input: AssetAccountInput) {
  return apiFetch<{ id: number }>(`/accounts/asset-accounts/${id}`, { method: "PUT", body: input });
}

export async function deleteAssetAccount(id: number) {
  await apiFetch<null>(`/accounts/asset-accounts/${id}`, { method: "DELETE" });
}
