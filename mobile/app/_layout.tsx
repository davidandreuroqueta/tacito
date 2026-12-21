import { DarkTheme, DefaultTheme, Stack, ThemeProvider } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { useEffect } from "react";
import { useColorScheme } from "react-native";
import { t } from "@/i18n/texts";
import { startBackgroundWork } from "@/state/backgroundWork";
import { useColors } from "@/ui/theme";

export default function Layout() {
  const colors = useColors();
  const base = useColorScheme() === "dark" ? DarkTheme : DefaultTheme;
  useEffect(startBackgroundWork, []);
  const theme = {
    ...base,
    colors: {
      ...base.colors,
      primary: colors.ink,
      background: colors.background,
      card: colors.background,
      text: colors.ink,
    },
  };
  return (
    <ThemeProvider value={theme}>
      <StatusBar style="auto" />
      <Stack
        screenOptions={{ headerShadowVisible: false, headerBackButtonDisplayMode: "minimal", title: "" }}
      >
        <Stack.Screen name="(tabs)" options={{ headerShown: false }} />
        <Stack.Screen
          name="record"
          options={{ headerShown: false, presentation: "fullScreenModal", gestureEnabled: false }}
        />
        <Stack.Screen name="meeting/[folder]" />
        <Stack.Screen name="meeting/project" options={{ presentation: "modal", title: t("chooseProject") }} />
        <Stack.Screen
          name="send/[folder]"
          options={{ presentation: "modal", title: t("sendToSharePoint") }}
        />
        <Stack.Screen name="project/[id]" options={{ presentation: "modal", title: t("newProject") }} />
      </Stack>
    </ThemeProvider>
  );
}
