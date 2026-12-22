import { NativeTabs } from "expo-router/native-tabs";
import { t } from "@/i18n/texts";
import { RecordAccessory } from "@/screens/RecordAccessory";
import { useWelcome } from "@/state/useWelcome";
import { HAS_ACCESSORY } from "@/ui/platform";
import { useColors } from "@/ui/theme";

export default function Tabs() {
  const colors = useColors();
  useWelcome();
  return (
    <NativeTabs
      tintColor={colors.pinkText}
      indicatorColor={colors.muted}
      minimizeBehavior="onScrollDown"
      {...(process.env.EXPO_OS === "android" && { backgroundColor: colors.background })}
    >
      {HAS_ACCESSORY && (
        <NativeTabs.BottomAccessory>
          <RecordAccessory />
        </NativeTabs.BottomAccessory>
      )}
      <NativeTabs.Trigger name="(meetings)">
        <NativeTabs.Trigger.Icon sf={{ default: "text.bubble", selected: "text.bubble.fill" }} md="chat" />
        <NativeTabs.Trigger.Label>{t("meetings")}</NativeTabs.Trigger.Label>
      </NativeTabs.Trigger>
      <NativeTabs.Trigger name="projects">
        <NativeTabs.Trigger.Icon sf={{ default: "folder", selected: "folder.fill" }} md="folder" />
        <NativeTabs.Trigger.Label>{t("projects")}</NativeTabs.Trigger.Label>
      </NativeTabs.Trigger>
      <NativeTabs.Trigger name="settings">
        <NativeTabs.Trigger.Icon sf={{ default: "gearshape", selected: "gearshape.fill" }} md="settings" />
        <NativeTabs.Trigger.Label>{t("settings")}</NativeTabs.Trigger.Label>
      </NativeTabs.Trigger>
    </NativeTabs>
  );
}
