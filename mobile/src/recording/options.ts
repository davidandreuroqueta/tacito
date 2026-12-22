import { AudioQuality, IOSOutputFormat, type RecordingOptions } from "expo-audio";
import { Platform } from "react-native";

const SPEECH_RATE = 16_000;
const BIT_RATE = 48_000;

const ON_IOS = Platform.OS === "ios";
export const RAW_FOLDER = ON_IOS ? "ExpoAudio" : "Audio";
const RAW_EXTENSION = ON_IOS ? ".caf" : ".aac";

export const rawPath = (folder: string): string => `${RAW_FOLDER}/${folder}${RAW_EXTENSION}`;

export function recordingOptions(folder: string): RecordingOptions {
  return {
    directory: "document",
    fileName: folder,
    extension: RAW_EXTENSION,
    sampleRate: SPEECH_RATE,
    numberOfChannels: 1,
    bitRate: BIT_RATE,
    isMeteringEnabled: true,
    android: { outputFormat: "aac_adts", audioEncoder: "aac" },
    ios: {
      outputFormat: IOSOutputFormat.LINEARPCM,
      audioQuality: AudioQuality.HIGH,
      linearPCMBitDepth: 16,
      linearPCMIsBigEndian: false,
      linearPCMIsFloat: false,
    },
    web: {},
  };
}
