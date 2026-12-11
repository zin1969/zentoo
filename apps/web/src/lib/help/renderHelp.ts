import { readFileSync } from "node:fs";
import path from "node:path";
import { Marked, type Tokens } from "marked";

export type HelpSection = { id: string; title: string };

// 見出しのリンク先（#…）。番号（「1. 」）と空白を除いた見出しの文字にする。
// 各画面の「?」から節へ飛べるよう、見出しを変えない限り同じ ID になる（M48）
function headingId(text: string, used: Set<string>) {
  const base = text.replace(/^\d+\.\s*/, "").replace(/[\s<>"'&]/g, "") || "section";
  let id = base;
  for (let n = 2; used.has(id); n++) id = `${base}-${n}`;
  used.add(id);
  return id;
}

// 使い方（`content/help.md`）を HTML にする（M48）。
// /help はビルド時に作る画面なので、ファイルを読むのはビルドのときだけ（本番のイメージに content は要らない）
export function renderHelp(): { html: string; sections: HelpSection[] } {
  const markdown = readFileSync(path.join(process.cwd(), "content", "help.md"), "utf8");
  const marked = new Marked();
  const tokens = marked.lexer(markdown);

  const used = new Set<string>();
  const headings = tokens
    .filter((token): token is Tokens.Heading => token.type === "heading")
    .map((heading) => ({ depth: heading.depth, title: heading.text, id: headingId(heading.text, used) }));

  let index = 0;
  marked.use({
    renderer: {
      heading({ tokens: inline, depth, text }) {
        const id = headings[index]?.title === text ? headings[index++].id : headingId(text, used);
        return `<h${depth} id="${id}">${this.parser.parseInline(inline)}</h${depth}>\n`;
      }
    }
  });

  return {
    html: marked.parser(tokens),
    sections: headings.filter((heading) => heading.depth === 2).map(({ id, title }) => ({ id, title }))
  };
}
