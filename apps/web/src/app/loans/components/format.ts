export function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

export function formatDate(date: string) {
  return date.replaceAll("-", "/");
}

// "2027-01"（か "2027-01-27"）→ "2027 年 1 月"
export function formatMonth(month: string) {
  const [year, number] = month.split("-");

  return `${year} 年 ${Number(number)} 月`;
}
