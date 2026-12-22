import { useSafeAreaInsets } from "react-native-safe-area-context";

type Sides = { paddingLeft: number; paddingRight: number };

export function useSides(): Sides {
  const { left, right } = useSafeAreaInsets();
  return { paddingLeft: left, paddingRight: right };
}
