import { useLocalSearchParams } from "expo-router";
import { KeyboardAvoidingView } from "react-native";
import { MeetingPage } from "@/screens/MeetingPage";
import { MeetingToolbar } from "@/screens/MeetingToolbar";
import { useMeeting } from "@/state/hooks";
import { layout } from "@/ui/parts";
import { IS_IOS } from "@/ui/platform";
import { useColors } from "@/ui/theme";
import { useSides } from "@/ui/useSides";

export default function MeetingScreen() {
  const { folder, at } = useLocalSearchParams<{ folder: string; at?: string }>();
  const colors = useColors();
  const sides = useSides();
  const meeting = useMeeting(folder);
  if (!meeting || meeting.deletedAt) return null;
  return (
    <KeyboardAvoidingView
      behavior={IS_IOS ? "padding" : "height"}
      style={[layout.fill, sides, { backgroundColor: colors.background }]}
    >
      <MeetingToolbar meeting={meeting} />
      <MeetingPage meeting={meeting} at={at === undefined ? undefined : Number(at)} />
    </KeyboardAvoidingView>
  );
}
