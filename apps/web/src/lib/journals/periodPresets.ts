// 仕訳一覧の期間のボタン。今日は端末のローカル日付で見る。
// 「今日」のほかは、終わりは月末・年末まで（先の日付のカードの引き落としなども出すため）

export type Period = { from: string; to: string };

function formatDate(date: Date) {
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");

  return `${date.getFullYear()}-${month}-${day}`;
}

// 今月から start か月後の 1 日 〜 end か月後の月末（負の数は前の月）
function months(today: Date, start: number, end: number): Period {
  return {
    from: formatDate(new Date(today.getFullYear(), today.getMonth() + start, 1)),
    to: formatDate(new Date(today.getFullYear(), today.getMonth() + end + 1, 0))
  };
}

export function currentMonth(today = new Date()): Period {
  return months(today, 0, 0);
}

export function periodPresets(today = new Date()): { label: string; period: Period }[] {
  const todayText = formatDate(today);

  return [
    // 今日の日付の仕訳だけ（先の引き落としに埋もれず、今日の買い物を見つけるため）
    { label: "今日", period: { from: todayText, to: todayText } },
    { label: "今月", period: currentMonth(today) },
    { label: "先月", period: months(today, -1, -1) },
    // 今月と、その前の 2 か月
    { label: "3 か月", period: months(today, -2, 0) },
    { label: "今年", period: { from: `${today.getFullYear()}-01-01`, to: `${today.getFullYear()}-12-31` } }
  ];
}
