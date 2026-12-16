import { defaultKeymap, history, historyKeymap } from "@codemirror/commands";
import {
  type EditorState,
  type Extension,
  RangeSetBuilder,
  StateEffect,
  StateField,
} from "@codemirror/state";
import { EditorState as State } from "@codemirror/state";
import {
  Decoration,
  type DecorationSet,
  EditorView,
  GutterMarker,
  WidgetType,
  gutter,
  keymap,
} from "@codemirror/view";
import { SCREENSHOT, normalized } from "../lib/notes";
import { styleOf, toggled } from "./styling";

export type EditorHooks = {
  changed: (content: string) => Promise<number[] | undefined>;
  store: (picture: Blob) => Promise<string | undefined>;
  picture: (path: string) => Promise<string>;
  time: (offset: number) => string;
};

const setTimes = StateEffect.define<number[]>();
const times = StateField.define<number[]>({
  create: () => [],
  update: (value, transaction) =>
    transaction.effects.reduce((latest, effect) => (effect.is(setTimes) ? effect.value : latest), value),
});

class TimeMarker extends GutterMarker {
  override elementClass: string;

  constructor(
    readonly label: string,
    look: string,
  ) {
    super();
    this.elementClass = look;
  }

  override eq(other: TimeMarker): boolean {
    return other.label === this.label && other.elementClass === this.elementClass;
  }

  override toDOM(): Node {
    return document.createTextNode(this.label);
  }
}

class PictureWidget extends WidgetType {
  constructor(
    readonly path: string,
    private load: (path: string) => Promise<string>,
  ) {
    super();
  }

  override eq(other: PictureWidget): boolean {
    return other.path === this.path;
  }

  override toDOM(view: EditorView): HTMLElement {
    const picture = document.createElement("img");
    picture.alt = this.path;
    picture.className = "cm-picture";
    picture.onload = () => view.requestMeasure();
    this.load(this.path).then(
      (source) => (picture.src = source),
      (problem: unknown) => console.error(problem),
    );
    return picture;
  }
}

function decorate(state: EditorState, hooks: EditorHooks): DecorationSet {
  const ranges = new RangeSetBuilder<Decoration>();
  for (let number = 1; number <= state.doc.lines; number += 1) {
    const line = state.doc.line(number);
    const style = styleOf(line.text);
    if (style.line) ranges.add(line.from, line.from, Decoration.line({ class: `cm-${style.line}` }));
    const pictures = Array.from(line.text.matchAll(SCREENSHOT), (found) => ({
      from: found.index,
      to: found.index + found[0].length,
      decoration: Decoration.replace({ widget: new PictureWidget(found[1] ?? "", hooks.picture) }),
    }));
    const spans = style.spans.map(({ from, to, look }) => ({
      from,
      to,
      decoration: Decoration.mark({ class: `cm-${look}` }),
    }));
    const all = [...pictures, ...spans].sort((first, second) => first.from - second.from);
    for (const { from, to, decoration } of all) ranges.add(line.from + from, line.from + to, decoration);
  }
  return ranges.finish();
}

function styling(hooks: EditorHooks): Extension {
  return StateField.define<DecorationSet>({
    create: (state) => decorate(state, hooks),
    update: (value, transaction) => (transaction.docChanged ? decorate(transaction.state, hooks) : value),
    provide: (field) => EditorView.decorations.from(field),
  });
}

function timeGutter(hooks: EditorHooks): Extension {
  return gutter({
    class: "cm-times",
    lineMarker(view, block) {
      const line = view.state.doc.lineAt(block.from);
      const offset = view.state.field(times)[line.number - 1];
      const shown = offset !== undefined && offset >= 0 && line.text.trim() !== "";
      return shown ? new TimeMarker(hooks.time(offset), `cm-at-${styleOf(line.text).line ?? "text"}`) : null;
    },
    lineMarkerChange: (update) =>
      update.docChanged || update.startState.field(times) !== update.state.field(times),
  });
}

function pictureIn(data: DataTransfer | null): File | undefined {
  const files = Array.from(data?.files ?? []);
  const picture = files.find((file) => file.type.startsWith("image/"));
  const hasText = data?.types.includes("text/plain") && !data.types.includes("Files");
  return hasText ? undefined : picture;
}

function toggleTask(event: MouseEvent, view: EditorView): boolean {
  const position = view.posAtCoords({ x: event.clientX, y: event.clientY });
  if (position === null || view.state.readOnly) return false;
  const line = view.state.doc.lineAt(position);
  const mark = toggled(line.text);
  const column = position - line.from;
  if (mark === undefined || column < 2 || column > 5) return false;
  event.preventDefault();
  view.dispatch({ changes: { from: line.from + 3, to: line.from + 4, insert: mark } });
  return true;
}

function insertPicture(view: EditorView, path: string): void {
  const { from, to } = view.state.selection.main;
  const before = from > 0 ? view.state.sliceDoc(from - 1, from) : "\n";
  const insert = `${before === "\n" ? "" : "\n"}![](${path})\n`;
  view.dispatch({
    changes: { from, to, insert },
    selection: { anchor: from + insert.length },
    scrollIntoView: true,
  });
}

function pasting(hooks: EditorHooks): Extension {
  const take = (event: Event, data: DataTransfer | null, view: EditorView) => {
    const picture = pictureIn(data);
    if (!picture || view.state.readOnly) return false;
    event.preventDefault();
    void hooks.store(picture).then((path) => path && insertPicture(view, path));
    return true;
  };
  return EditorView.domEventHandlers({
    paste: (event, view) => take(event, event.clipboardData, view),
    drop: (event, view) => take(event, event.dataTransfer, view),
    mousedown: toggleTask,
  });
}

export class NotesEditor {
  private view: EditorView;
  private sending = false;
  private waiting = false;
  private loading = false;

  constructor(
    parent: HTMLElement,
    private hooks: EditorHooks,
  ) {
    this.view = new EditorView({ parent, state: this.state("", [], false) });
  }

  private state(content: string, offsets: number[], readOnly: boolean): EditorState {
    return State.create({
      doc: normalized(content),
      extensions: [
        times.init(() => offsets),
        timeGutter(this.hooks),
        styling(this.hooks),
        pasting(this.hooks),
        history(),
        keymap.of([...defaultKeymap, ...historyKeymap]),
        State.readOnly.of(readOnly),
        EditorView.lineWrapping,
        EditorView.contentAttributes.of({ spellcheck: "true" }),
        EditorView.clipboardInputFilter.of(normalized),
        EditorView.updateListener.of((update) => {
          if (update.docChanged && !this.loading) void this.send();
        }),
      ],
    });
  }

  load(content: string, offsets: number[], readOnly: boolean): void {
    this.loading = true;
    this.view.setState(this.state(content, offsets, readOnly));
    this.loading = false;
  }

  private async send(): Promise<void> {
    this.waiting = true;
    if (this.sending) return;
    this.sending = true;
    while (this.waiting) {
      this.waiting = false;
      const sent = this.view.state.doc;
      const marks = await this.hooks.changed(sent.toString()).catch((problem: unknown) => {
        console.error("notes.write", problem);
        return undefined;
      });
      if (marks && this.view.state.doc === sent) this.view.dispatch({ effects: setTimes.of(marks) });
    }
    this.sending = false;
  }

  append(content: string): void {
    const end = this.view.state.doc.length;
    this.view.dispatch({
      changes: { from: end, insert: content },
      effects: EditorView.scrollIntoView(end, { y: "end" }),
    });
  }

  insertPicture(path: string): void {
    insertPicture(this.view, path);
  }

  content(): string {
    return this.view.state.doc.toString();
  }

  focus(): void {
    this.view.focus();
  }

  destroy(): void {
    this.view.destroy();
  }
}
