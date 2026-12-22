import * as Haptics from "expo-haptics";
import { useRouter } from "expo-router";
import { useState } from "react";
import { beginRecording } from "@/recording/begin";
import { useSession } from "@/state/hooks";

export function useRecordButton(project?: string) {
  const router = useRouter();
  const [starting, setStarting] = useState(false);
  const recording = useSession((state) => state.phase !== "idle");
  const press = async (): Promise<void> => {
    if (starting) return;
    setStarting(true);
    try {
      if (!(await beginRecording(project))) return;
      if (!recording) void Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium);
      router.push("/record");
    } finally {
      setStarting(false);
    }
  };
  return { recording, starting, press };
}
