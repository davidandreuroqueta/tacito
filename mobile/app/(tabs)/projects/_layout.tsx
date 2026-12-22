import { t } from "@/i18n/texts";
import { TabStack } from "@/ui/tabStack";

export default function Layout() {
  return <TabStack title={t("projects")} />;
}
