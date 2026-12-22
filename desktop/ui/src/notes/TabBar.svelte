<script lang="ts">
  import { rove } from "../lib/keys";
  import { type Tab, tabTitle } from "../lib/notes";
  import { t } from "../lib/l10n";
  import type { Notebook } from "./notebook.svelte";

  let { notebook }: { notebook: Notebook } = $props();

  function hasBadge(tab: Tab): boolean {
    if (tab === "live") return notebook.thinking !== undefined;
    return tab === "before" && notebook.panel.goalsNotice;
  }
</script>

<div role="tablist" aria-label={t("Notes")}>
  {#each notebook.tabs as tab (tab)}
    {@const selected = tab === notebook.shownTab}
    <button
      role="tab"
      id="notes-tab-{tab}"
      aria-controls="notes-panel"
      aria-selected={selected}
      tabindex={selected ? 0 : -1}
      class:selected
      onkeydown={rove}
      onclick={() => notebook.show(tab)}
    >
      {tabTitle(tab)}
      {#if !selected && hasBadge(tab)}<i></i>{/if}
    </button>
  {/each}
</div>

<style>
  div {
    display: flex;
    gap: 2px;
    padding: 3px;
    border-radius: 13px;
    margin-right: 2px;
    background: rgb(var(--shade) / 6.5%);
  }

  button {
    display: flex;
    height: 28px;
    flex: 1;
    align-items: center;
    justify-content: center;
    gap: 5px;
    border-radius: 10px;
    color: var(--secondary);
    font-size: 13px;
    font-weight: 550;
  }

  button:hover:not(.selected) {
    color: var(--ink);
  }

  .selected {
    background: var(--strong);
    color: var(--on-strong);
    font-weight: 650;
  }

  i {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--pink);
  }
</style>
