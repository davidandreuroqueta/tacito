import { setAudioModeAsync } from "expo-audio";
import { meetingAudio } from "@modules/meeting-audio";

export async function toRecord(): Promise<void> {
  await setAudioModeAsync({
    allowsRecording: true,
    allowsBackgroundRecording: true,
    playsInSilentMode: true,
    interruptionMode: "doNotMix",
  });
  await meetingAudio?.allowHaptics();
}

export const toListen = (): Promise<void> =>
  setAudioModeAsync({
    allowsRecording: false,
    allowsBackgroundRecording: false,
    playsInSilentMode: true,
    shouldPlayInBackground: true,
    interruptionMode: "doNotMix",
  });
