import { SymbolView, type SymbolViewProps } from "expo-symbols";
import { View, type ColorValue } from "react-native";

const ICONS = {
  add: { ios: "plus", android: "add", web: "add" },
  back: { ios: "chevron.left", android: "arrow_back", web: "arrow_back_ios_new" },
  audio: { ios: "waveform", android: "graphic_eq", web: "graphic_eq" },
  back10: { ios: "gobackward.10", android: "replay_10", web: "replay_10" },
  calendar: { ios: "calendar", android: "calendar_month", web: "calendar_month" },
  call: { ios: "phone.fill", android: "call", web: "call" },
  check: { ios: "checkmark", android: "check", web: "check" },
  clock: { ios: "clock", android: "schedule", web: "schedule" },
  close: { ios: "xmark", android: "close", web: "close" },
  cloud: { ios: "icloud.and.arrow.up", android: "cloud_upload", web: "cloud_upload" },
  computer: { ios: "laptopcomputer", android: "computer", web: "computer" },
  copy: { ios: "doc.on.doc", android: "content_copy", web: "content_copy" },
  download: { ios: "arrow.down.circle", android: "download", web: "download" },
  flag: { ios: "flag.fill", android: "flag", web: "flag" },
  folder: { ios: "folder", android: "folder", web: "folder" },
  forward10: { ios: "goforward.10", android: "forward_10", web: "forward_10" },
  hide: { ios: "chevron.down", android: "keyboard_arrow_down", web: "keyboard_arrow_down" },
  lock: { ios: "lock", android: "lock", web: "lock" },
  meetings: { ios: "text.bubble", android: "chat", web: "chat" },
  next: { ios: "chevron.right", android: "chevron_right", web: "chevron_right" },
  notes: { ios: "square.and.pencil", android: "edit_note", web: "edit_note" },
  pause: { ios: "pause.fill", android: "pause", web: "pause" },
  people: { ios: "person.2", android: "group", web: "group" },
  play: { ios: "play.fill", android: "play_arrow", web: "play_arrow" },
  record: { ios: "record.circle", android: "radio_button_checked", web: "radio_button_checked" },
  recordFilled: { ios: "record.circle.fill", android: "radio_button_checked", web: "radio_button_checked" },
  settings: { ios: "gearshape", android: "settings", web: "settings" },
  silent: { ios: "mic.slash", android: "mic_off", web: "mic_off" },
  sparkles: { ios: "sparkles", android: "auto_awesome", web: "auto_awesome" },
  stop: { ios: "stop.fill", android: "stop", web: "stop" },
  text: { ios: "doc.text", android: "description", web: "description" },
  trash: { ios: "trash", android: "delete", web: "delete" },
  warning: { ios: "exclamationmark.triangle", android: "warning", web: "warning" },
} as const satisfies Record<string, SymbolViewProps["name"]>;

export type IconName = keyof typeof ICONS;

export function Icon({ name, color, size = 20 }: { name: IconName; color: ColorValue; size?: number }) {
  return (
    <View accessibilityElementsHidden importantForAccessibility="no-hide-descendants">
      <SymbolView name={ICONS[name]} tintColor={color} size={size} style={{ width: size, height: size }} />
    </View>
  );
}
