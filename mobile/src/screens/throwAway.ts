import * as Haptics from "expo-haptics";
import { library } from "@/state/app";

export function throwAway(folder: string): void {
  void Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium);
  library.throwAway(folder);
}
