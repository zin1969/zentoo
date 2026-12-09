import AppShell from "../../components/AppShell";
import TagsSection from "../components/TagsSection";

// タグの管理（M45）
export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">タグ</h1>
      <TagsSection />
    </AppShell>
  );
}
