import { Stack } from "expo-router";
import { useColors } from "@/ui/theme";

export function TabStack({ title }: { title: string }) {
  const colors = useColors();
  return (
    <Stack
      screenOptions={{
        title,
        headerLargeTitleEnabled: true,
        headerLargeTitleShadowVisible: false,
        headerShadowVisible: false,
        headerBackButtonDisplayMode: "minimal",
        headerTintColor: colors.ink,
        contentStyle: { backgroundColor: colors.background },
      }}
    />
  );
}
