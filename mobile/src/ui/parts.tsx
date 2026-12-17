import type { ReactNode } from "react";
import {
  ActivityIndicator,
  Platform,
  Pressable,
  StyleSheet,
  Text,
  View,
  type PressableProps,
  type TextProps,
} from "react-native";
import { Icon, type IconName } from "@/ui/icon";
import { GUTTER, useColors, type Colors } from "@/ui/theme";

const RIPPLE = { color: "#8080801f", foreground: true };

const pressed = (style: object) => (state: { pressed: boolean }) => [
  style,
  state.pressed && Platform.OS === "ios" && styles.pressed,
];

type Variant = "display" | "title" | "heading" | "body" | "strong" | "detail" | "section";

export function Words({
  as = "body",
  style,
  tone,
  ...rest
}: TextProps & { as?: Variant; tone?: keyof Colors }) {
  const colors = useColors();
  const quiet = as === "detail" || as === "section";
  return (
    <Text {...rest} style={[styles[as], { color: colors[tone ?? (quiet ? "secondary" : "ink")] }, style]} />
  );
}

type ButtonProps = {
  label: string;
  onPress: () => void;
  icon?: IconName;
  kind?: "strong" | "outline" | "danger";
  busy?: boolean;
  disabled?: boolean;
  grow?: boolean;
};

export function Button({ label, onPress, icon, kind = "outline", busy, disabled, grow }: ButtonProps) {
  const colors = useColors();
  const strong = kind === "strong";
  const ink = { strong: colors.onStrong, outline: colors.ink, danger: colors.pinkText }[kind];
  const box = {
    backgroundColor: strong ? colors.strong : "transparent",
    borderColor: strong ? colors.strong : colors.border,
    opacity: disabled ? 0.4 : 1,
  };
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ disabled: Boolean(disabled), busy: Boolean(busy) }}
      disabled={Boolean(disabled) || Boolean(busy)}
      android_ripple={RIPPLE}
      onPress={onPress}
      style={pressed([styles.button, box, grow && styles.grow])}
    >
      {busy ? (
        <ActivityIndicator size="small" color={ink} />
      ) : (
        icon && <Icon name={icon} color={ink} size={18} />
      )}
      <Text numberOfLines={1} style={[styles.buttonLabel, { color: ink }]}>
        {label}
      </Text>
    </Pressable>
  );
}

export function IconButton({ name, label, ...rest }: { name: IconName; label: string } & PressableProps) {
  const colors = useColors();
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      hitSlop={8}
      android_ripple={{ color: RIPPLE.color, borderless: true, radius: 24 }}
      {...rest}
      style={styles.iconButton}
    >
      <Icon name={name} color={colors.ink} size={22} />
    </Pressable>
  );
}

type ChipProps = { label: string; icon?: IconName; onPress?: () => void; next?: boolean };

export function Chip({ label, icon, onPress, next }: ChipProps) {
  const colors = useColors();
  return (
    <Pressable
      accessibilityRole={onPress ? "button" : "text"}
      disabled={!onPress}
      hitSlop={6}
      android_ripple={RIPPLE}
      onPress={onPress}
      style={pressed([styles.chip, { backgroundColor: colors.chip }])}
    >
      {icon && <Icon name={icon} color={colors.secondary} size={15} />}
      <Text numberOfLines={1} style={[styles.chipLabel, { color: onPress ? colors.ink : colors.secondary }]}>
        {label}
      </Text>
      {next && <Icon name="next" color={colors.secondary} size={12} />}
    </Pressable>
  );
}

export function Group({ title, help, children }: { title?: string; help?: string; children: ReactNode }) {
  const colors = useColors();
  return (
    <View style={styles.group}>
      {title && <Words as="section">{title}</Words>}
      <View style={[styles.card, { backgroundColor: colors.card, borderColor: colors.border }]}>
        {children}
      </View>
      {help && <Words as="detail">{help}</Words>}
    </View>
  );
}

type RowProps = {
  title: string;
  detail?: string | undefined;
  icon?: IconName;
  onPress?: () => void;
  end?: ReactNode;
  tone?: keyof Colors;
  first?: boolean;
};

export function Row({ title, detail, icon, onPress, end, tone, first }: RowProps) {
  const colors = useColors();
  const line = !first && { borderTopColor: colors.hairline, borderTopWidth: StyleSheet.hairlineWidth };
  return (
    <Pressable
      accessibilityRole={onPress ? "button" : "none"}
      disabled={!onPress}
      android_ripple={RIPPLE}
      onPress={onPress}
      style={pressed([styles.row, line])}
    >
      {icon && <Icon name={icon} color={colors[tone ?? "ink"]} size={22} />}
      <View style={styles.rowText}>
        <Words as="strong" tone={tone ?? "ink"}>
          {title}
        </Words>
        {detail && <Words as="detail">{detail}</Words>}
      </View>
      {end === undefined && onPress ? <Icon name="next" color={colors.secondary} size={14} /> : end}
    </Pressable>
  );
}

type NoticeProps = { icon: IconName; title: string; detail?: string; children?: ReactNode; calm?: boolean };

export function Notice({ icon, title, detail, children, calm }: NoticeProps) {
  const colors = useColors();
  return (
    <View
      accessibilityLiveRegion="polite"
      style={[styles.notice, { backgroundColor: calm ? colors.chip : colors.warningSoft }]}
    >
      <Icon name={icon} color={calm ? colors.ink : colors.warning} size={20} />
      <View style={styles.noticeText}>
        <Words as="strong">{title}</Words>
        {detail && <Words as="detail">{detail}</Words>}
        {children && <View style={styles.noticeActions}>{children}</View>}
      </View>
    </View>
  );
}

export function Progress({ share }: { share: number }) {
  const colors = useColors();
  return (
    <View
      accessibilityRole="progressbar"
      accessibilityValue={{ min: 0, max: 100, now: Math.round(share * 100) }}
      style={[styles.track, { backgroundColor: colors.muted }]}
    >
      <View style={[styles.bar, { backgroundColor: colors.pink, width: `${Math.round(share * 100)}%` }]} />
    </View>
  );
}

const styles = StyleSheet.create({
  pressed: { opacity: 0.6 },
  grow: { flex: 1, paddingHorizontal: 12 },
  display: { fontSize: 32, lineHeight: 38, fontWeight: "700", letterSpacing: -0.6 },
  title: { fontSize: 28, lineHeight: 34, fontWeight: "700", letterSpacing: -0.4 },
  heading: { fontSize: 20, lineHeight: 26, fontWeight: "600" },
  body: { fontSize: 17, lineHeight: 25 },
  strong: { fontSize: 17, lineHeight: 23, fontWeight: "600" },
  detail: { fontSize: 15, lineHeight: 21 },
  section: { fontSize: 15, lineHeight: 21, fontWeight: "600" },
  button: {
    minHeight: 48,
    paddingHorizontal: 20,
    borderRadius: 24,
    borderWidth: 1,
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "center",
    gap: 8,
    overflow: "hidden",
  },
  buttonLabel: { fontSize: 16, fontWeight: "600", flexShrink: 1 },
  iconButton: { width: 44, height: 44, alignItems: "center", justifyContent: "center" },
  chip: {
    minHeight: 34,
    paddingHorizontal: 12,
    borderRadius: 17,
    flexDirection: "row",
    alignItems: "center",
    gap: 6,
    overflow: "hidden",
    maxWidth: "100%",
  },
  chipLabel: { fontSize: 15, flexShrink: 1 },
  group: { gap: 8 },
  card: { borderRadius: 16, borderWidth: 1, overflow: "hidden" },
  row: {
    minHeight: 56,
    paddingHorizontal: 16,
    paddingVertical: 12,
    flexDirection: "row",
    alignItems: "center",
    gap: 14,
  },
  rowText: { flex: 1, gap: 2 },
  notice: { borderRadius: 16, padding: 16, flexDirection: "row", gap: 12 },
  noticeText: { flex: 1, gap: 4 },
  noticeActions: { flexDirection: "row", flexWrap: "wrap", gap: 8, marginTop: 10 },
  track: { height: 6, borderRadius: 3, overflow: "hidden" },
  bar: { height: 6, borderRadius: 3 },
});

export const layout = StyleSheet.create({
  fill: { flex: 1 },
  page: { paddingHorizontal: GUTTER, paddingBottom: 32, gap: 24 },
  chips: { flexDirection: "row", flexWrap: "wrap", gap: 8 },
  across: { flexDirection: "row", alignItems: "center", gap: 10 },
});
