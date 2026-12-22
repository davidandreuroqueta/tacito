import { requestNotificationPermissionsAsync, requestRecordingPermissionsAsync } from "expo-audio";
import { randomUUID } from "expo-crypto";
import { Paths } from "expo-file-system";
import { Alert, Linking, Platform } from "react-native";
import { megabytes, t } from "@/i18n/texts";
import { session } from "@/state/app";
import { tellFailure } from "@/ui/tellFailure";

const NEEDED_BYTES = 300_000_000;

async function microphoneAllowed(): Promise<boolean> {
  const { granted } = await requestRecordingPermissionsAsync();
  if (!granted) {
    Alert.alert(t("microphoneDenied"), t("microphoneDeniedDetail"), [
      { text: t("cancel"), style: "cancel" },
      { text: t("openSettings"), onPress: () => void Linking.openSettings() },
    ]);
  }
  if (granted && Platform.OS === "android") await requestNotificationPermissionsAsync();
  return granted;
}

function spaceLeft(): boolean {
  const enough = Platform.OS === "web" || Paths.availableDiskSpace > NEEDED_BYTES;
  if (!enough) Alert.alert(t("noSpace"), t("noSpaceDetail", { size: megabytes(NEEDED_BYTES) }));
  return enough;
}

export async function beginRecording(project = ""): Promise<boolean> {
  if (session.busy()) return true;
  if (!(await microphoneAllowed()) || !spaceLeft()) return false;
  try {
    await session.start({ id: randomUUID(), title: t("untitled"), project, system: Platform.OS });
    return true;
  } catch (error) {
    tellFailure("couldNotRecord", "couldNotRecordDetail", error);
    return false;
  }
}
