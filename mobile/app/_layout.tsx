import { DarkTheme, DefaultTheme, Stack, ThemeProvider } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { useEffect } from "react";
import { StyleSheet, useColorScheme } from "react-native";
import { GestureHandlerRootView } from "react-native-gesture-handler";
import { t } from "@/i18n/texts";
import { useRecordIntent } from "@/recording/recordIntent";
import { startBackgroundWork } from "@/state/backgroundWork";
import { useColors } from "@/ui/theme";

export const unstable_settings = { anchor: "(tabs)" };

export default function Layout() {
  const colors = useColors();
  const base = useColorScheme() === "dark" ? DarkTheme : DefaultTheme;
  useEffect(startBackgroundWork, []);
  useRecordIntent();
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
  const modal = { presentation: "modal" } as const;
  return (
    <GestureHandlerRootView style={styles.root}>
      <ThemeProvider value={theme}>
        <StatusBar style="auto" />
        <Stack
          screenOptions={{ headerShadowVisible: false, headerBackButtonDisplayMode: "minimal", title: "" }}
        >
          <Stack.Screen name="(tabs)" options={{ headerShown: false }} />
          <Stack.Screen name="welcome" options={{ ...modal, headerShown: false, gestureEnabled: false }} />
          <Stack.Screen name="record" options={{ headerShown: false, presentation: "fullScreenModal" }} />
          <Stack.Screen name="import" options={{ headerShown: false, animation: "fade" }} />
          <Stack.Screen name="meeting/[folder]" />
          <Stack.Screen name="meeting/project" options={{ ...modal, title: t("chooseProject") }} />
          <Stack.Screen name="send/[folder]" options={{ ...modal, title: t("sendToSharePoint") }} />
          <Stack.Screen name="project/[id]" options={{ ...modal, title: t("newProject") }} />
        </Stack>
      </ThemeProvider>
    </GestureHandlerRootView>
  );
}

const styles = StyleSheet.create({ root: { flex: 1 } });
