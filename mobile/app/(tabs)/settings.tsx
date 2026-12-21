import Constants from "expo-constants";
import { useState, useSyncExternalStore } from "react";
import { Alert, ScrollView, Switch } from "react-native";
import { megabytes, t } from "@/i18n/texts";
import { ModelCard } from "@/screens/ModelCard";
import { canSignIn, onAccountChange, signedInAs, signIn, signOut } from "@/sharepoint/account";
import { settings } from "@/state/app";
import { useModel, useSettings } from "@/state/hooks";
import { removeModel } from "@/transcription/download";
import { MODEL } from "@/transcription/model";
import { Field } from "@/ui/field";
import { useTabPageTop } from "@/ui/insets";
import { Group, layout, Notice, Row, Words } from "@/ui/parts";
import { useColors } from "@/ui/theme";

function Transcriber() {
  const model = useModel();
  if (model.kind !== "ready") return <ModelCard />;
  return (
    <Group title={t("transcriber")} help={t("transcriberHelp")}>
      <Row first icon="check" title={t("transcriberReady")} />
      <Row
        icon="trash"
        tone="pinkText"
        title={t("deleteTranscriber", { size: megabytes(MODEL.bytes) })}
        end={null}
        onPress={removeModel}
      />
    </Group>
  );
}

function Account() {
  const user = useSyncExternalStore(onAccountChange, signedInAs);
  const enter = async (): Promise<void> => {
    try {
      await signIn();
    } catch (error) {
      Alert.alert(t("signIn"), error instanceof Error ? error.message : String(error));
    }
  };
  if (!canSignIn) {
    return (
      <Group title={t("account")} help={t("notConnectedDetail")}>
        <Row first icon="cloud" title={t("notAvailable")} />
      </Group>
    );
  }
  return (
    <Group title={t("account")}>
      <Row first icon="cloud" title={user || t("signedOut")} />
      <Row title={t(user ? "signOut" : "signIn")} onPress={() => void (user ? signOut() : enter())} />
    </Group>
  );
}

export default function SettingsScreen() {
  const colors = useColors();
  const paddingTop = useTabPageTop();
  const { name, shareAudio } = useSettings();
  const [typed, setTyped] = useState(name);
  return (
    <ScrollView
      contentInsetAdjustmentBehavior="automatic"
      style={{ backgroundColor: colors.background }}
      contentContainerStyle={[layout.page, { paddingTop }]}
      keyboardDismissMode="interactive"
      keyboardShouldPersistTaps="handled"
    >
      <Words as="display">{t("settings")}</Words>
      <Field
        label={t("yourName")}
        help={t("yourNameHelp")}
        value={typed}
        autoComplete="name"
        onChangeText={(text) => {
          setTyped(text);
          settings.change({ name: text.trim() });
        }}
      />
      <Transcriber />
      <Group title={t("sendToComputer")} help={`${t("includeAudioHelp")} ${t("openItThere")}`}>
        <Row
          first
          title={t("includeAudio")}
          end={
            <Switch
              accessibilityLabel={t("includeAudio")}
              value={shareAudio}
              trackColor={{ true: colors.pink, false: colors.muted }}
              thumbColor="#ffffff"
              onValueChange={(on) => {
                settings.change({ shareAudio: on });
              }}
            />
          }
        />
      </Group>
      <Account />
      <Notice calm icon="lock" title={t("privacy")} detail={t("privacyDetail")} />
      <Words as="detail">{t("version", { version: Constants.expoConfig?.version ?? "" })}</Words>
    </ScrollView>
  );
}
