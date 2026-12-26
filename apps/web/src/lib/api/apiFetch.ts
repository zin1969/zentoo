// src/lib/api/apiFetch.ts
import { translateApiErrors } from "./translateApiErrors";

export type ApiErrorBody = {
  errors?: string[];
  error?: string;
  message?: string;
  code?: string;
};

export class ApiError extends Error {
  status: number;
  // errors は画面に出す日本語にしてある
  data: ApiErrorBody | null;
  // API から届いたままの errors（英語。文で見分けるとき用）
  rawErrors: string[];

  constructor(status: number, data: ApiErrorBody | null) {
    super(`API Error: ${status}`);
    this.status = status;
    const errors = data?.errors;
    this.rawErrors = Array.isArray(errors) ? errors : [];
    this.data = data && this.rawErrors.length > 0 ? { ...data, errors: translateApiErrors(this.rawErrors) } : data;
  }
}

type FetchOptions = {
  method?: "GET" | "POST" | "PUT" | "DELETE";
  body?: unknown;
};

export async function apiFetch<T>(
  path: string,
  options: FetchOptions = {}
): Promise<T> {
  const res = await fetch(`/api${path}`, {
    method: options.method || "GET",
    headers: {
      "Content-Type": "application/json"
    },
    body: options.body ? JSON.stringify(options.body) : undefined
  });

  const data = await res.json().catch(() => null);

  if (!res.ok) {
    throw new ApiError(res.status, data);
  }

  return data;
}
