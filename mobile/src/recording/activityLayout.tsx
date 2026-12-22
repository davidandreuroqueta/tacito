import { Button, HStack, Image, Label, Spacer, Text, VStack } from "@expo/ui/swift-ui";
import {
  buttonStyle,
  font,
  frame,
  lineLimit,
  monospacedDigit,
  multilineTextAlignment,
  padding,
  tint,
} from "@expo/ui/swift-ui/modifiers";
import { createLiveActivity } from "expo-widgets";

export type ActivityProps = {
  live: boolean;
  since: number;
  clock: string;
  state: string;
  toggle: string;
  finish: string;
};

const RecordingActivity = (props: ActivityProps) => {
  "widget";
  const pink = "#ff2d55";
  const longest = 86_400_000;
  const mark = <Image systemName={props.live ? "waveform" : "pause.fill"} color={pink} size={16} />;
  const time = (size: number) =>
    props.live ? (
      <Text
        timerInterval={{ lower: new Date(props.since), upper: new Date(props.since + longest) }}
        countsDown={false}
        modifiers={[
          font({ size, weight: "semibold" }),
          monospacedDigit(),
          multilineTextAlignment("trailing"),
        ]}
      />
    ) : (
      <Text modifiers={[font({ size, weight: "semibold" }), monospacedDigit()]}>{props.clock}</Text>
    );
  const wide = [frame({ maxWidth: longest }), font({ size: 16, weight: "semibold" })];
  const buttons = (
    <HStack spacing={10}>
      <Button target={props.live ? "pause" : "resume"} modifiers={[buttonStyle("bordered"), tint("#ffffff")]}>
        <Label
          title={props.toggle}
          systemImage={props.live ? "pause.fill" : "record.circle"}
          modifiers={wide}
        />
      </Button>
      <Button target="finish" modifiers={[buttonStyle("borderedProminent"), tint(pink)]}>
        <Label title={props.finish} systemImage="stop.fill" modifiers={wide} />
      </Button>
    </HStack>
  );
  return {
    banner: (
      <VStack alignment="leading" spacing={12} modifiers={[padding({ all: 16 })]}>
        <HStack spacing={10}>
          {mark}
          <Text modifiers={[font({ size: 17, weight: "semibold" }), lineLimit(1)]}>{props.state}</Text>
          <Spacer />
          <HStack modifiers={[frame({ width: 96, alignment: "trailing" })]}>{time(24)}</HStack>
        </HStack>
        {buttons}
      </VStack>
    ),
    compactLeading: mark,
    compactTrailing: <HStack modifiers={[frame({ width: 52, alignment: "trailing" })]}>{time(14)}</HStack>,
    minimal: mark,
    expandedLeading: <HStack modifiers={[padding({ leading: 8, top: 4 })]}>{mark}</HStack>,
    expandedTrailing: <HStack modifiers={[frame({ width: 84, alignment: "trailing" })]}>{time(20)}</HStack>,
    expandedCenter: (
      <Text modifiers={[font({ size: 15, weight: "semibold" }), lineLimit(1)]}>{props.state}</Text>
    ),
    expandedBottom: buttons,
  };
};

export const recordingActivity = createLiveActivity("RecordingActivity", RecordingActivity);
