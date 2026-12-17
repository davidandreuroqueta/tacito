import { Platform } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

const ABOVE_TITLE = 24;
const SCROLL_VIEW_ADDS_THE_INSET = Platform.OS === "ios";

export function useTabPageTop(): number {
  const { top } = useSafeAreaInsets();
  return SCROLL_VIEW_ADDS_THE_INSET ? ABOVE_TITLE : top + ABOVE_TITLE;
}
