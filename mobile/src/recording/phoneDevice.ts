import { AudioModule, setAudioModeAsync, type AudioRecorder } from "expo-audio";
import { recordingOptions } from "@/recording/options";
import type { Device } from "@/recording/session";

const NO_SOUND_DB = -160;

let recorder: AudioRecorder | undefined;

function started(): AudioRecorder {
  if (!recorder) throw new Error("the recorder is not ready");
  return recorder;
}

export const phoneDevice: Device = {
  start: async (folder) => {
    await setAudioModeAsync({
      allowsRecording: true,
      allowsBackgroundRecording: true,
      playsInSilentMode: true,
      interruptionMode: "doNotMix",
    });
    const next = new AudioModule.AudioRecorder({ isMeteringEnabled: true });
    await next.prepareToRecordAsync(recordingOptions(folder));
    next.record();
    recorder = next;
  },
  pause: () => {
    started().pause();
  },
  resume: () => {
    started().record();
  },
  stop: async () => {
    const stopping = started();
    await stopping.stop();
    recorder = undefined;
    stopping.release();
    await setAudioModeAsync({
      allowsRecording: false,
      allowsBackgroundRecording: false,
      playsInSilentMode: true,
    });
  },
  status: () => {
    const { isRecording, durationMillis, metering } = started().getStatus();
    return { recording: isRecording, seconds: durationMillis / 1000, level: metering ?? NO_SOUND_DB };
  },
};
