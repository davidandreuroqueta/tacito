<script lang="ts">
  import { onMount } from "svelte";
  import { picture } from "../lib/bridge";
  import { clock, duration } from "../lib/format";
  import { encodedPicture } from "../lib/pictures";
  import { NotesEditor } from "./editor";
  import type { Notebook } from "./notebook.svelte";

  let { notebook }: { notebook: Notebook } = $props();
  let parent: HTMLElement;

  const time = (offset: number) =>
    notebook.state === "loose" ? clock(new Date(notebook.start.getTime() + offset * 1000)) : duration(offset);

  onMount(() => {
    const editor = new NotesEditor(parent, {
      changed: (content) => notebook.changed(content),
      store: async (blob) => notebook.saveScreenshot(await encodedPicture(blob)),
      picture: (path) => picture(notebook.panel.folder ?? "", path),
      time,
    });
    notebook.attach({
      load: (content, times) => editor.load(content, times, notebook.readOnly),
      append: (content) => editor.append(content),
      insertPicture: (path) => editor.insertPicture(path),
      content: () => editor.content(),
      focus: () => editor.focus(),
    });
    if (notebook.shownTab === "notes") editor.focus();
    return () => {
      notebook.attach(undefined);
      editor.destroy();
    };
  });
</script>

<div class="editor" bind:this={parent}></div>

<style>
  .editor {
    height: 100%;
  }

  .editor :global(.cm-editor) {
    height: 100%;
    outline: none;
  }

  .editor :global(.cm-scroller) {
    overflow: auto;
    font-family: inherit;
    line-height: 1.3;
  }

  .editor :global(.cm-gutters) {
    border: 0;
    background: transparent;
    color: var(--tertiary);
  }

  .editor :global(.cm-times) {
    width: 49px;
  }

  .editor :global(.cm-times .cm-gutterElement) {
    display: flex;
    align-items: flex-start;
    justify-content: flex-end;
    padding: 4px 7px 0 0;
    font-size: 10.5px;
    font-variant-numeric: tabular-nums;
    letter-spacing: 0.02em;
  }

  .editor :global(.cm-times .cm-at-heading-1) {
    padding-top: 7px;
  }

  .editor :global(.cm-times .cm-at-heading-2) {
    padding-top: 12px;
  }

  .editor :global(.cm-times .cm-at-heading-3) {
    padding-top: 10px;
  }

  .editor :global(.cm-times .cm-at-quote) {
    padding-top: 3px;
  }

  .editor :global(.cm-content) {
    padding: 10px 0 24px;
    caret-color: var(--ink);
    font-size: 13.5px;
    user-select: text;
    -webkit-user-select: text;
  }

  .editor :global(.cm-line) {
    padding: 1px 14px 2px 5px;
  }

  .editor :global(.cm-heading-1),
  .editor :global(.cm-heading-2),
  .editor :global(.cm-heading-3) {
    padding-top: 7px;
    font-weight: 650;
  }

  .editor :global(.cm-heading-1:first-child) {
    padding-top: 0;
  }

  .editor :global(.cm-heading-1) {
    font-size: 18px;
    font-weight: 740;
  }

  .editor :global(.cm-heading-2) {
    font-size: 15.5px;
  }

  .editor :global(.cm-heading-3) {
    font-size: 14px;
  }

  .editor :global(.cm-task) {
    padding-left: 35px;
    text-indent: -30px;
  }

  .editor :global(.cm-bullet) {
    padding-left: 15px;
    text-indent: -10px;
  }

  .editor :global(.cm-quote) {
    position: relative;
    padding: 0 14px 0 14px;
    color: var(--secondary);
  }

  .editor :global(.cm-quote)::before {
    position: absolute;
    inset: 0 auto 0 0;
    width: 2.5px;
    background: var(--pink);
    content: "";
  }

  .editor :global(.cm-marker) {
    color: var(--tertiary);
  }

  .editor :global(.cm-bold) {
    font-weight: 650;
  }

  .editor :global(.cm-done) {
    color: var(--secondary);
    text-decoration: line-through;
  }

  .editor :global(.cm-open) {
    color: var(--orange);
    cursor: default;
  }

  .editor :global(.cm-quiet) {
    color: var(--secondary);
  }

  .editor :global(.cm-picture) {
    display: inline-block;
    max-width: 100%;
    border-radius: 6px;
    vertical-align: top;
  }
</style>
