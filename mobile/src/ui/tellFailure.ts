import { Alert } from "react-native";
import { t, type TextKey } from "@/i18n/texts";

export function tellFailure(title: TextKey, detail: TextKey, error: unknown): void {
  console.warn(`${title}:`, error);
  Alert.alert(t(title), t(detail));
}
