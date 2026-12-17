import { useAudioPlayer, useAudioPlayerStatus } from "expo-audio";
import { AUDIO_FILE } from "@/meetings/library";
import { library, session } from "@/state/app";

export type Player = {
  playing: boolean;
  seconds: number;
  total: number;
  toggle: () => void;
  playAt: (seconds: number) => void;
};

export function usePlayer(folder: string, available: boolean): Player | undefined {
  const source = available ? library.files.uri(library.path(folder, AUDIO_FILE)) : null;
  const player = useAudioPlayer(source);
  const status = useAudioPlayerStatus(player);
  if (!available || session.busy()) return undefined;
  return {
    playing: status.playing,
    seconds: status.currentTime,
    total: status.duration,
    toggle: () => {
      if (status.playing) player.pause();
      else player.play();
    },
    playAt: (seconds) => {
      void player.seekTo(seconds).then(() => {
        player.play();
      });
    },
  };
}
