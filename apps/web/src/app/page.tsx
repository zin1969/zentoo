import Link from "next/link";
import AppShell from "./components/AppShell";
import AvailableMoneyCard from "./components/AvailableMoneyCard";
import BalanceShortfallWarning from "./components/BalanceShortfallWarning";
import PayLaterReminder from "./components/PayLaterReminder";
import UncategorizedReminder from "./components/UncategorizedReminder";
import { MENU_SECTIONS } from "./components/menu";

export default function Home() {
  return (
    <AppShell headerLeft={<h1 className="text-xl font-semibold text-foreground">Zentoo</h1>}>
      {/* 引き落としで預金口座の残高が足りなくなるときだけ出る（M38） */}
      <BalanceShortfallWarning />
      {/* 請求書で払う後払いの、期日が過ぎた（赤）・7 日以内の（黄）請求（M52） */}
      <PayLaterReminder />
      {/* 次の給料日まで、本当に使えるお金（M41） */}
      <AvailableMoneyCard />
      {/* 金額と払い方だけの登録（M56） */}
      <Link
        href="/quick-entry"
        className="rounded-xl bg-blue-600 px-4 py-3 text-center text-base font-medium text-white shadow-sm transition-colors hover:bg-blue-700"
      >
        かんたん入力（金額と払い方だけ）
      </Link>
      {/* 科目を選ばずに登録した支出があるときだけ出る（M56）。人ごとに消せる */}
      <UncategorizedReminder place="home" />
      <nav className="flex flex-col gap-6">
        {MENU_SECTIONS.map((section) => (
          <section key={section.title} className="flex flex-col gap-3">
            <h2 className="text-sm font-semibold text-black/60 dark:text-white/60">{section.title}</h2>
            <ul className="grid gap-3 lg:grid-cols-2">
              {section.items.map((item) => (
                <li key={item.href}>
                  <Link
                    href={item.href}
                    className="flex h-full flex-col gap-0.5 rounded-xl border border-black/10 bg-white px-4 py-3 shadow-sm transition-colors hover:border-blue-500 dark:border-white/10 dark:bg-black/20"
                  >
                    <span className="text-base font-medium text-foreground">{item.title}</span>
                    <span className="text-sm text-black/60 dark:text-white/60">{item.description}</span>
                  </Link>
                </li>
              ))}
            </ul>
          </section>
        ))}
      </nav>
    </AppShell>
  );
}
