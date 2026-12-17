<script lang="ts">
  import { Eye, EyeOff, ScanSearch, X } from "lucide";
  import { desktop } from "../lib/desktop.svelte";
  import { t } from "../lib/l10n";
  import IconButton from "../parts/IconButton.svelte";
  import type { Notebook } from "./notebook.svelte";
  import StateCapsule from "./StateCapsule.svelte";
  import TabBar from "./TabBar.svelte";
  import TimeRow from "./TimeRow.svelte";

  let { notebook, close }: { notebook: Notebook; close: () => void } = $props();
  const timing = $derived(notebook.panel.timing);
  const sharing = $derived(
    desktop.hiddenWhenSharing
      ? t("Hidden when sharing the screen (press to show it)")
      : t("Visible when sharing the screen (press to hide it)"),
  );
  const hide = $derived(desktop.shortcut ? t("Hide the panel (%@)", desktop.shortcut) : t("Hide the panel"));
</script>

<header data-tauri-drag-region>
  <div class="top" data-tauri-drag-region>
    <StateCapsule {notebook} />
    <h1 class="ellipsis" title={notebook.title} data-tauri-drag-region>{notebook.title || t("Notes")}</h1>
    <nav>
      <IconButton
        icon={ScanSearch}
        help={t("Capture an area of the screen (pasted into the notes)")}
        act={() => notebook.capture()}
      />
      {#if desktop.windows}
        <IconButton
          icon={desktop.hiddenWhenSharing ? EyeOff : Eye}
          help={sharing}
          act={() => notebook.toggleSharing()}
        />
      {/if}
      <IconButton icon={X} help={hide} act={close} />
    </nav>
  </div>
  {#if notebook.recording && timing}<TimeRow {notebook} {timing} />{/if}
  {#if notebook.tabs.length > 1}<TabBar {notebook} />{/if}
</header>

<style>
  header {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 12px 12px 10px 14px;
  }

  .top {
    display: flex;
    min-height: 28px;
    align-items: center;
    gap: 9px;
  }

  h1 {
    flex: 1;
    font-size: 14px;
    font-weight: 650;
  }

  nav {
    display: flex;
    flex: none;
    gap: 1px;
  }
</style>
