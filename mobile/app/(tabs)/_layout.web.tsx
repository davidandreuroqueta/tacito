import { Tabs } from "expo-router";
import { t, type TextKey } from "@/i18n/texts";
import { Icon, type IconName } from "@/ui/icon";
import { useColors } from "@/ui/theme";

const TABS: { name: string; label: TextKey; icon: IconName }[] = [
  { name: "(meetings)", label: "meetings", icon: "meetings" },
  { name: "projects", label: "projects", icon: "folder" },
  { name: "settings", label: "settings", icon: "settings" },
];

export default function WebTabs() {
  const colors = useColors();
  return (
    <Tabs
      screenOptions={{
        headerShown: false,
        tabBarActiveTintColor: colors.ink,
        tabBarInactiveTintColor: colors.secondary,
        tabBarStyle: {
          height: 64,
          paddingBottom: 8,
          borderTopColor: colors.hairline,
          backgroundColor: colors.background,
        },
      }}
    >
      {TABS.map(({ name, label, icon }) => (
        <Tabs.Screen
          key={name}
          name={name}
          options={{
            title: t(label),
            tabBarIcon: ({ color }) => <Icon name={icon} color={color} size={24} />,
          }}
        />
      ))}
    </Tabs>
  );
}
