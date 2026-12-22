import { useAudioPlayer } from "expo-audio";
import { useEffect, useMemo, useSyncExternalStore } from "react";
import { AUDIO_FILE } from "@/meetings/library";
import type { Meeting } from "@/meetings/meta";
import { turnAt, type Turn } from "@/meetings/transcript";
import { JUMP, Playback, type Moment } from "@/playback/playback";
import { toListen } from "@/recording/audioMode";
import { library } from "@/state/app";
import { useSession } from "@/state/hooks";

const UPDATE_MS = 250;
const SEEK_BUTTONS = {
  showSeekForward: true,
  showSeekBackward: true,
  seekForwardInterval: JUMP,
  seekBackwardInterval: JUMP,
};

export function usePlayback({ folder, title, hasAudio, seconds }: Meeting): Playback | undefined {
  const recording = useSession((state) => state.phase !== "idle");
  const source = hasAudio && !recording ? library.files.uri(library.path(folder, AUDIO_FILE)) : null;
  const player = useAudioPlayer(source, { updateInterval: UPDATE_MS });
  const playback = useMemo(() => {
    const play = async (): Promise<void> => {
      await toListen();
      player.setActiveForLockScreen(true, { title, artist: "Tácito" }, SEEK_BUTTONS);
      player.play();
    };
    return new Playback(
      {
        play: () => void play(),
        pause: () => {
          player.pause();
        },
        seekTo: (at) => player.seekTo(at),
        setPlaybackRate: (rate) => {
          player.setPlaybackRate(rate);
        },
      },
      seconds,
    );
  }, [player, seconds, title]);
  useEffect(() => {
    const updates = player.addListener("playbackStatusUpdate", (status) => {
      playback.heard(status);
    });
    return () => {
      updates.remove();
    };
  }, [player, playback]);
  return source ? playback : undefined;
}

export const useMoment = <Value extends string | number | boolean>(
  playback: Playback,
  pick: (moment: Moment) => Value,
): Value => useSyncExternalStore(playback.subscribe, () => pick(playback.current()));

const never = () => () => undefined;

export function useTurnNow(playback: Playback | undefined, turns: Turn[]): number {
  return useSyncExternalStore(playback?.subscribe ?? never, () => {
    const { playing, seconds } = playback?.current() ?? { playing: false, seconds: 0 };
    return playing || seconds > 0 ? turnAt(turns, seconds) : -1;
  });
}
