import { useCallback, useEffect, useRef } from "react";
import type { FlatList } from "react-native";
import type { Turn } from "@/meetings/transcript";

const SETTLE_MS = 80;
const OPENED_MS = 700;
const NEAR_THE_TOP = 0.3;

type Missed = { index: number; averageItemLength: number };

export function useFollowing(now: number) {
  const list = useRef<FlatList<Turn>>(null);
  const following = useRef(true);
  const placed = useRef(false);

  const show = useCallback((index: number, animated = true): void => {
    list.current?.scrollToIndex({ index, viewPosition: NEAR_THE_TOP, animated });
  }, []);

  useEffect(() => {
    if (now < 0 || !following.current) return undefined;
    if (placed.current) {
      show(now);
      return undefined;
    }
    show(now, false);
    const opened = setTimeout(() => {
      placed.current = true;
    }, OPENED_MS);
    return () => {
      clearTimeout(opened);
    };
  }, [now, show]);

  const onLayout = useCallback((): void => {
    if (now >= 0 && !placed.current && following.current) show(now, false);
  }, [now, show]);

  const onScrollToIndexFailed = useCallback(
    ({ index, averageItemLength }: Missed): void => {
      list.current?.scrollToOffset({ offset: index * averageItemLength, animated: false });
      setTimeout(() => {
        show(index);
      }, SETTLE_MS);
    },
    [show],
  );

  const follow = useCallback((): void => {
    following.current = true;
  }, []);

  const stopFollowing = useCallback((): void => {
    following.current = false;
  }, []);

  return { list, follow, stopFollowing, onLayout, onScrollToIndexFailed };
}
