import { StyleSheet, View } from "react-native";
import { t } from "@/i18n/texts";
import type { Meeting } from "@/meetings/meta";
import type { Summary, Task } from "@/meetings/summary";
import { offerComputer } from "@/sharing/offer";
import { library, summaries } from "@/state/app";
import { useSummaries } from "@/state/hooks";
import type { Problem } from "@/summary/summaries";
import { writerState } from "@/summary/writer";
import { Button, Notice, Progress, Words } from "@/ui/parts";
import { useColors } from "@/ui/theme";

function Part({ title, lines }: { title: string; lines: string[] }) {
  const colors = useColors();
  if (lines.length === 0) return null;
  return (
    <View style={styles.part}>
      <Words as="heading" accessibilityRole="header">
        {title}
      </Words>
      {lines.map((line) => (
        <View key={line} style={styles.line}>
          <View style={[styles.dot, { backgroundColor: colors.pink }]} />
          <Words selectable style={styles.text}>
            {line}
          </Words>
        </View>
      ))}
    </View>
  );
}

const taskLine = ({ what, who }: Task): string => (who ? `${what} (${who})` : what);

function Written({ summary }: { summary: Summary }) {
  return (
    <>
      {summary.overview && <Words selectable>{summary.overview}</Words>}
      <Part title={t("decisions")} lines={summary.decisions} />
      <Part title={t("tasks")} lines={summary.tasks.map(taskLine)} />
      <Part title={t("points")} lines={summary.points} />
      <Words as="detail">{t("writtenHere")}</Words>
    </>
  );
}

function ComputerCard({ meeting, missing }: { meeting: Meeting; missing: boolean }) {
  return (
    <Notice
      calm
      icon="computer"
      title={t(missing ? "summaryOnComputer" : "moreOnComputer")}
      detail={t("moreOnComputerDetail")}
    >
      <Button
        kind={missing ? "strong" : "outline"}
        label={t("sendToComputer")}
        onPress={() => void offerComputer(meeting)}
      />
    </Notice>
  );
}

function WriteIt({ folder, problem }: { folder: string; problem: Problem | undefined }) {
  const state = writerState();
  if (state === "off" || state === "downloading") {
    return <Words as="detail">{t(state === "off" ? "writerOff" : "writerDownloading")}</Words>;
  }
  if (state !== "ready") return null;
  if (problem === "refused") {
    return <Notice calm icon="sparkles" title={t("summaryFailed")} detail={t("summaryRefused")} />;
  }
  return (
    <Notice
      calm
      icon="sparkles"
      title={t(problem ? "summaryFailed" : "summaryOnPhone")}
      detail={t(problem ? "summaryRetry" : "summaryOnPhoneDetail")}
    >
      <Button kind="strong" label={t("writeSummary")} onPress={() => void summaries.write(folder)} />
    </Notice>
  );
}

export function SummaryTab({ meeting }: { meeting: Meeting }) {
  const { folder } = meeting;
  const work = useSummaries();
  const mine = work?.folder === folder ? work : undefined;
  if (mine && !mine.problem) {
    return (
      <View style={styles.progress}>
        <Words as="strong">{t("writingSummary")}</Words>
        <Progress share={Math.max(0.03, mine.share)} />
      </View>
    );
  }
  const summary = library.summary(folder);
  return (
    <View style={styles.summary}>
      {summary ? <Written summary={summary} /> : <WriteIt folder={folder} problem={mine?.problem} />}
      <ComputerCard meeting={meeting} missing={!summary && writerState() !== "ready"} />
    </View>
  );
}

const styles = StyleSheet.create({
  summary: { gap: 20 },
  part: { gap: 10 },
  line: { flexDirection: "row", gap: 12 },
  dot: { width: 6, height: 6, borderRadius: 3, marginTop: 10 },
  text: { flex: 1 },
  progress: { gap: 10 },
});
