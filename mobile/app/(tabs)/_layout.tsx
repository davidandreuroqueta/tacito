import { NativeTabs } from "expo-router/native-tabs";
import { t } from "@/i18n/texts";
import { useColors } from "@/ui/theme";

export default function Tabs() {
  const colors = useColors();
  return (
    <NativeTabs
      tintColor={colors.ink}
      indicatorColor={colors.muted}
      {...(process.env.EXPO_OS === "android" && { backgroundColor: colors.background })}
    >
      <NativeTabs.Trigger name="index">
        <NativeTabs.Trigger.Icon sf="text.bubble" md="chat" />
        <NativeTabs.Trigger.Label>{t("meetings")}</NativeTabs.Trigger.Label>
      </NativeTabs.Trigger>
      <NativeTabs.Trigger name="projects">
        <NativeTabs.Trigger.Icon sf="folder" md="folder" />
        <NativeTabs.Trigger.Label>{t("projects")}</NativeTabs.Trigger.Label>
      </NativeTabs.Trigger>
      <NativeTabs.Trigger name="settings">
        <NativeTabs.Trigger.Icon sf="gearshape" md="settings" />
        <NativeTabs.Trigger.Label>{t("settings")}</NativeTabs.Trigger.Label>
      </NativeTabs.Trigger>
    </NativeTabs>
  );
}
