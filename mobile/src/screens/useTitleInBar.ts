import { useNavigation } from "expo-router";
import { useHeaderHeight } from "expo-router/react-navigation";
import { useCallback, useLayoutEffect, useState } from "react";
import type { NativeScrollEvent, NativeSyntheticEvent } from "react-native";
import { IS_IOS } from "@/ui/platform";

const HEADING = 40;

export function useTitleInBar(title: string): (event: NativeSyntheticEvent<NativeScrollEvent>) => void {
  const navigation = useNavigation();
  const underBar = useHeaderHeight();
  const [passed, setPassed] = useState(false);

  useLayoutEffect(() => {
    navigation.setOptions({ title: passed ? title : "" });
  }, [navigation, passed, title]);

  return useCallback(
    ({ nativeEvent }) => {
      setPassed(nativeEvent.contentOffset.y + (IS_IOS ? underBar : 0) > HEADING);
    },
    [underBar],
  );
}
