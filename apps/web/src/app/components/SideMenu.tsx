"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { MENU_SECTIONS } from "./menu";

// 今の画面のメニュー項目（修正・コピー・設定など、下の階層の画面も含める）
function isCurrent(pathname: string, href: string) {
  return pathname === href || pathname.startsWith(`${href}/`);
}

// PC の幅（lg 以上）だけに出す、左のメニュー（M30）。スクロールしても見えるよう、画面の高さに固定する
export default function SideMenu() {
  const pathname = usePathname();

  return (
    <nav
      aria-label="メニュー"
      className="hidden shrink-0 border-r border-black/10 bg-white lg:sticky lg:top-0 lg:block lg:h-screen lg:w-60 lg:overflow-y-auto dark:border-white/10 dark:bg-black/20"
    >
      <Link
        href="/"
        className={`block px-5 py-5 text-lg font-semibold ${pathname === "/" ? "text-blue-600 dark:text-blue-400" : "text-foreground"}`}
      >
        Zentoo
      </Link>
      <div className="flex flex-col gap-4 pb-6">
        {MENU_SECTIONS.map((section) => (
          <div key={section.title}>
            <h2 className="px-5 pb-1 text-xs font-semibold text-black/45 dark:text-white/45">{section.title}</h2>
            <ul className="flex flex-col">
              {section.items.map((item) => {
                const current = isCurrent(pathname, item.href);

                return (
                  <li key={item.href}>
                    <Link
                      href={item.href}
                      aria-current={current ? "page" : undefined}
                      className={`block px-5 py-1.5 text-sm transition-colors ${
                        current
                          ? "bg-blue-50 font-medium text-blue-700 dark:bg-blue-900/30 dark:text-blue-300"
                          : "text-black/70 hover:bg-black/5 hover:text-black dark:text-white/70 dark:hover:bg-white/5 dark:hover:text-white"
                      }`}
                    >
                      {item.title}
                    </Link>
                  </li>
                );
              })}
            </ul>
          </div>
        ))}
      </div>
    </nav>
  );
}
