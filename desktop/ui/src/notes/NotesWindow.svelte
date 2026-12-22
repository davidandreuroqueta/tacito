<script lang="ts">
  import { onMount } from "svelte";
  import { call, closeWindow, on } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { within } from "../lib/keys";
  import { t } from "../lib/l10n";
  import AfterView from "./AfterView.svelte";
  import BeforeView from "./BeforeView.svelte";
  import LiveView from "./LiveView.svelte";
  import { footerText } from "./footer";
  import { notebook } from "./notebook.svelte";
  import NotesEditorView from "./NotesEditorView.svelte";
  import PanelHeader from "./PanelHeader.svelte";
  import TranscriptView from "./TranscriptView.svelte";

  const title = $derived(notebook.title ? t("Notes · %@", notebook.title) : t("Notes"));

  $effect(() => {
    if (desktop.notebook) void notebook.receive(desktop.notebook);
  });
  $effect(() => notebook.heartbeat(desktop.now, desktop.seconds));

  onMount(() => {
    const stops = [
      notebook.follow(),
      on("plugins", () => void readPlugins()),
      on("shown", () => notebook.shownTab === "notes" && notebook.show("notes")),
    ];
    void readPlugins();
    return () => stops.forEach((stop) => stop());
  });

  async function readPlugins(): Promise<void> {
    const listed = await call("plugins.list").catch(() => undefined);
    notebook.panel.receivePlugins(listed);
  }

  function shortcuts(event: KeyboardEvent): void {
    const escapes = event.key === "Escape" && !within(event, "input, textarea");
    if (!escapes && !(event.ctrlKey && event.key.toLowerCase() === "w")) return;
    event.preventDefault();
    closeWindow();
  }
</script>

<svelte:head><title>{title}</title></svelte:head>
<svelte:window onkeydown={shortcuts} />

<main>
  <PanelHeader {notebook} close={closeWindow} />
  <div
    class="body"
    id="notes-panel"
    role="tabpanel"
    aria-labelledby={notebook.tabs.length > 1 ? `notes-tab-${notebook.shownTab}` : undefined}
    aria-label={notebook.tabs.length > 1 ? undefined : t("Notes")}
  >
    <div class="tab" class:hidden={notebook.shownTab !== "notes"}><NotesEditorView {notebook} /></div>
    {#if notebook.shownTab === "live"}
      <LiveView {notebook} />
    {:else if notebook.shownTab === "after"}
      <AfterView panel={notebook.panel} />
    {:else if notebook.shownTab === "before"}
      <BeforeView panel={notebook.panel} />
    {:else if notebook.shownTab === "transcript"}
      <TranscriptView {notebook} />
    {/if}
  </div>
  <footer class="ellipsis" class:notice={notebook.footerNotice !== undefined}>{footerText(notebook)}</footer>
</main>

<style>
  main {
    display: flex;
    height: 100%;
    flex-direction: column;
    overflow: hidden;
    border-radius: calc(22px * var(--corners, 1));
    background: var(--background);
    box-shadow: inset 0 0 0 1px rgb(var(--shade) / 14%);
  }

  .body {
    min-height: 0;
    flex: 1;
    border: solid rgb(var(--shade) / 7%);
    border-width: 1px 0;
    margin: 0 1px;
    background: var(--card);
  }

  .tab {
    height: 100%;
  }

  .hidden {
    display: none;
  }

  footer {
    flex: none;
    padding: 7px 14px 9px;
    border-radius: 0 0 calc(21px * var(--corners, 1)) calc(21px * var(--corners, 1));
    margin: 0 1px 1px;
    background: var(--card);
    color: var(--secondary);
    font-size: 12px;
  }

  .notice {
    color: var(--orange);
  }
</style>
