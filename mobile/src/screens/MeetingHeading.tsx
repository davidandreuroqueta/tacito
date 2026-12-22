import { useRouter } from "expo-router";
import { StyleSheet, View } from "react-native";
import { dateAndTime, duration, t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import { TitleField } from "@/screens/TitleField";
import { Chip, layout, Notice, Words } from "@/ui/parts";

export function MeetingHeading({ meeting }: { meeting: Meeting }) {
  const router = useRouter();
  const { folder, start, seconds, project, sharePoint, warnings } = meeting;
  return (
    <>
      <View style={styles.heading}>
        <TitleField folder={folder} />
        <View style={layout.chips}>
          <Chip icon="calendar" label={dateAndTime(start)} />
          <Chip icon="clock" label={duration(seconds)} />
          <Chip
            next
            icon="folder"
            label={project || t("noProject")}
            onPress={() => {
              router.push({ pathname: "/meeting/project", params: { folder } });
            }}
          />
        </View>
        {sharePoint?.state === "sent" && (
          <Words as="detail" tone="green">
            {t("sentAs", { path: sharePoint.detail ?? "" })}
          </Words>
        )}
      </View>
      {warnings.map((warning) => (
        <Notice key={warning} icon="warning" title={warning} />
      ))}
    </>
  );
}

const styles = StyleSheet.create({ heading: { gap: 12 } });
