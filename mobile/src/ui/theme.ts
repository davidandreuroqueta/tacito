import { Dimensions, useColorScheme } from "react-native";
import { IS_IOS } from "@/ui/platform";

const LIGHT = {
  ink: "#16161d",
  secondary: "#6b6b78",
  background: "#ffffff",
  grouped: "#f6f6fa",
  card: "#ffffff",
  muted: "#eeeef3",
  border: "#e8e8ef",
  hairline: "#ececef",
  chip: "#f3f3f5",
  strong: "#16161d",
  onStrong: "#ffffff",
  pink: "#ff2d55",
  pinkText: "#d81f4a",
  pinkSoft: "#fff0f2",
  green: "#1f8a3b",
  blue: "#0a6cff",
  red: "#e02d3c",
  warning: "#b45309",
  warningSoft: "#fff7ed",
};

export type Colors = typeof LIGHT;

const DARK: Colors = {
  ink: "#f2f2f6",
  secondary: "#a0a0ae",
  background: "#17171d",
  grouped: "#121217",
  card: "#202028",
  muted: "#2b2b35",
  border: "#30303b",
  hairline: "#2a2a33",
  chip: "#262630",
  strong: "#f2f2f6",
  onStrong: "#16161d",
  pink: "#ff2d55",
  pinkText: "#ff7a94",
  pinkSoft: "#3b1b24",
  green: "#5fd07c",
  blue: "#0a6cff",
  red: "#e02d3c",
  warning: "#f0b35c",
  warningSoft: "#33261a",
};

export const useColors = (): Colors => (useColorScheme() === "dark" ? DARK : LIGHT);

const WIDE_PHONE = 414;
export const GUTTER = IS_IOS && Dimensions.get("window").width >= WIDE_PHONE ? 20 : 16;

export const READING = { width: "100%", maxWidth: 680, alignSelf: "center" } as const;
