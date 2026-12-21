import { useEffect, useRef, useState, type ComponentRef } from "react";
import { StyleSheet, Text, TextInput, View } from "react-native";
import { t } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import { withoutParagraph, writtenAt, type Paragraph } from "@/meetings/notes";
import { library } from "@/state/app";
import { useColors } from "@/ui/theme";

const EMPTY: Paragraph[] = [{ t: 0, text: "" }];

function savedNotes(folder: string): Paragraph[] {
  const saved = library.notes(folder);
  return saved.length > 0 ? saved : EMPTY;
}

export function NotesEditor({ folder, now }: { folder: string; now: () => number }) {
  const colors = useColors();
  const [paragraphs, setParagraphs] = useState(() => savedNotes(folder));
  const [focus, setFocus] = useState<number>();
  const fields = useRef<(ComponentRef<typeof TextInput> | null)[]>([]);

  useEffect(() => {
    if (focus !== undefined) fields.current[focus]?.focus();
  }, [focus, paragraphs.length]);

  const change = (next: Paragraph[]): void => {
    const kept = next.length > 0 ? next : EMPTY;
    setParagraphs(kept);
    library.saveNotes(folder, kept);
  };

  const write = (index: number, text: string): void => {
    change(writtenAt(paragraphs, index, text, now()));
    const added = text.split("\n").length - 1;
    if (added > 0) setFocus(index + added);
  };

  const addAfter = (index: number): void => {
    write(index, `${paragraphs[index]?.text ?? ""}\n`);
  };

  const removeIfEmpty = (index: number): void => {
    if (index === 0 || paragraphs[index]?.text) return;
    change(withoutParagraph(paragraphs, index));
    setFocus(index - 1);
  };

  const alone = paragraphs.length === 1;
  return (
    <View style={styles.notes}>
      {paragraphs.map((paragraph, index) => (
        <View key={index} style={styles.paragraph}>
          <Text style={[styles.time, { color: colors.secondary }]}>
            {paragraph.text ? clock(paragraph.t) : ""}
          </Text>
          <TextInput
            ref={(field) => {
              fields.current[index] = field;
            }}
            multiline
            scrollEnabled={false}
            submitBehavior="submit"
            accessibilityLabel={t("myNotes")}
            value={paragraph.text}
            placeholder={alone ? t("writeNotes") : ""}
            placeholderTextColor={colors.secondary}
            selectionColor={colors.pink}
            style={[styles.text, { color: colors.ink }]}
            onFocus={() => {
              setFocus(index);
            }}
            onChangeText={(text) => {
              write(index, text);
            }}
            onSubmitEditing={() => {
              addAfter(index);
            }}
            onKeyPress={({ nativeEvent }) => {
              if (nativeEvent.key === "Backspace") removeIfEmpty(index);
            }}
          />
        </View>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  notes: { gap: 2 },
  paragraph: { flexDirection: "row", gap: 10 },
  time: {
    width: 44,
    fontSize: 13,
    lineHeight: 25,
    paddingTop: 6,
    textAlign: "right",
    fontVariant: ["tabular-nums"],
  },
  text: { flex: 1, fontSize: 17, lineHeight: 25, paddingTop: 6, paddingBottom: 6 },
});
