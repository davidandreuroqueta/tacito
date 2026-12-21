import { useEffect, useState } from "react";
import { Keyboard, Platform } from "react-native";

const [SHOWING, HIDING] =
  Platform.OS === "ios"
    ? (["keyboardWillShow", "keyboardWillHide"] as const)
    : (["keyboardDidShow", "keyboardDidHide"] as const);

export function useKeyboardShown(): boolean {
  const [shown, setShown] = useState(() => Keyboard.isVisible());
  useEffect(() => {
    const listeners = [
      Keyboard.addListener(SHOWING, () => {
        setShown(true);
      }),
      Keyboard.addListener(HIDING, () => {
        setShown(false);
      }),
    ];
    return () => {
      for (const listener of listeners) listener.remove();
    };
  }, []);
  return shown;
}
