import type { Device } from "@/recording/session";

const SPEECH_DB = -24;
const SWING_DB = 18;

let recordedBefore = 0;
let since = 0;

const now = (): number => Date.now() / 1000;
const seconds = (): number => recordedBefore + (since ? now() - since : 0);

export const device: Device = {
  start: () => {
    recordedBefore = 0;
    since = now();
    return Promise.resolve();
  },
  pause: () => {
    recordedBefore = seconds();
    since = 0;
  },
  resume: () => {
    since = now();
  },
  stop: () => {
    since = 0;
    return Promise.resolve();
  },
  status: () => {
    const at = seconds() * 3;
    const level = SPEECH_DB + SWING_DB * Math.sin(at) * Math.sin(at * 2.7);
    return { recording: since > 0, seconds: seconds(), level };
  },
};
