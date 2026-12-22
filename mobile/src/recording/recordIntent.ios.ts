import { removePendingInvocationAsync, useAppIntents, type AppIntentInvocation } from "expo-app-intents";
import { useRouter } from "expo-router";
import { beginRecording } from "@/recording/begin";

const STILL_WANTED_MS = 15_000;

const wantsToRecord = ({ name, createdAt }: AppIntentInvocation): boolean =>
  name === "record" && Date.now() - createdAt < STILL_WANTED_MS;

export function useRecordIntent(): void {
  const router = useRouter();
  useAppIntents(async (pending) => {
    await Promise.all(pending.map(({ id }) => removePendingInvocationAsync(id)));
    if (pending.some(wantsToRecord) && (await beginRecording())) router.navigate("/record");
  });
}
