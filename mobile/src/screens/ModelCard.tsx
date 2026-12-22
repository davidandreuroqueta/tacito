import { NetworkStateType, useNetworkState } from "expo-network";
import { View } from "react-native";
import { megabytes, t } from "@/i18n/texts";
import { useModel } from "@/state/hooks";
import { cancelDownload, downloadModel } from "@/transcription/download";
import { MODEL } from "@/transcription/model";
import { Button, Notice, Progress } from "@/ui/parts";

const SIZE = megabytes(MODEL.bytes);

export function ModelCard() {
  const model = useModel();
  const { type } = useNetworkState();
  if (model.kind === "ready") return null;
  if (model.kind === "checking") return <Notice calm icon="download" title={t("checking")} />;
  if (model.kind === "downloading") {
    return (
      <View style={{ gap: 12 }}>
        <Notice calm icon="download" title={t("downloading", { percent: Math.round(model.share * 100) })}>
          <Button label={t("stopDownload")} onPress={cancelDownload} />
        </Notice>
        <Progress share={model.share} />
      </View>
    );
  }
  const cellular = type === NetworkStateType.CELLULAR ? ` ${t("onCellular")}` : "";
  const missing = `${t("transcriberMissingDetail", { size: SIZE })}${cellular}`;
  return (
    <Notice
      calm
      icon="download"
      title={t(model.failed ? "downloadFailed" : "transcriberMissing")}
      detail={model.failed ? t("downloadFailedDetail") : missing}
    >
      <Button kind="strong" label={t("download", { size: SIZE })} onPress={() => void downloadModel()} />
    </Notice>
  );
}
