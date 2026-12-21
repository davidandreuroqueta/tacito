import { StyleSheet, TextInput, View, type TextInputProps } from "react-native";
import { Words } from "@/ui/parts";
import { useColors } from "@/ui/theme";

type FieldProps = { label: string; help?: string; error?: string | undefined } & TextInputProps;

export function Field({ label, help, error, ...rest }: FieldProps) {
  const colors = useColors();
  const note = error ?? help;
  return (
    <View style={styles.field}>
      <Words as="section">{label}</Words>
      <TextInput
        accessibilityLabel={label}
        placeholderTextColor={colors.secondary}
        selectionColor={colors.pink}
        {...rest}
        style={[
          styles.input,
          {
            color: colors.ink,
            backgroundColor: colors.chip,
            borderColor: error ? colors.warning : colors.chip,
          },
        ]}
      />
      {note && (
        <Words as="detail" tone={error ? "warning" : "secondary"}>
          {note}
        </Words>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  field: { gap: 8 },
  input: { minHeight: 52, borderRadius: 14, borderWidth: 1, paddingHorizontal: 16, fontSize: 17 },
});
