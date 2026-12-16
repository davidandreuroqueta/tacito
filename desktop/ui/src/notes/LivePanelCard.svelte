<script lang="ts">
  import { Check, ChevronDown, Plus } from "lucide";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { GROUPS, type LivePanel, groupTitle, itemKey, itemLine, panelSummary } from "../lib/live";
  import Card from "../parts/Card.svelte";
  import Icon from "../parts/Icon.svelte";
  import type { Notebook } from "./notebook.svelte";

  let { notebook, panel }: { notebook: Notebook; panel: LivePanel } = $props();
  const open = $derived(notebook.panelOpen);
</script>

<Card>
  <button
    class="header"
    aria-expanded={open}
    aria-label={open ? t("Collapse the panel") : t("Expand the panel")}
    onclick={() => (notebook.panelOpen = !open)}
  >
    <h2>{t("Panel")}</h2>
    {#if open}
      <span class="digits">{t("up to %@", duration(panel.covered))}</span>
    {:else}
      <span class="digits ellipsis counts">{panelSummary(panel)}</span>
    {/if}
    <i class:open><Icon icon={ChevronDown} size={14} weight={2.4} /></i>
  </button>
  {#if open}
    {#each GROUPS.filter((group) => panel[group].length > 0) as group (group)}
      <h3 class="label">{groupTitle(group)} <small class="digits">{panel[group].length}</small></h3>
      {#each panel[group] as item, index (index)}
        {@const inserted = notebook.inserted.has(itemKey(item, group))}
        <div>
          <time class="digits">{item.at === undefined ? "" : duration(item.at)}</time>
          <p class="selectable">{itemLine(item)}</p>
          <button
            class="insert"
            class:inserted
            title={inserted ? t("Already in notes") : t("Insert into notes")}
            aria-label={inserted ? t("In notes") : t("Insert into notes")}
            onclick={() => notebook.insertItem(item, group)}
          >
            <Icon icon={inserted ? Check : Plus} size={13} weight={2.8} />
          </button>
        </div>
      {/each}
    {/each}
    <footer>{t("Catches up on its own every 3 min")}</footer>
  {/if}
</Card>

<style>
  .header {
    display: flex;
    width: 100%;
    align-items: baseline;
    gap: 8px;
    text-align: left;
  }

  h2 {
    flex: none;
    font-size: 14px;
    font-weight: 650;
  }

  span {
    flex: 1;
    color: var(--secondary);
    font-size: 12px;
  }

  .counts {
    text-align: right;
  }

  i {
    align-self: center;
    color: var(--secondary);
    rotate: -90deg;
    transition: rotate 0.15s;
  }

  i.open {
    rotate: 0deg;
  }

  h3 {
    padding: 11px 0 3px;
  }

  small {
    padding-left: 3px;
    font-size: inherit;
    opacity: 0.7;
  }

  div {
    display: flex;
    align-items: baseline;
    gap: 6px;
    padding: 4.75px 0;
  }

  time {
    width: 38px;
    flex: none;
    color: var(--secondary);
    font-size: 12px;
    font-weight: 550;
  }

  p {
    flex: 1;
    min-width: 0;
    overflow-wrap: anywhere;
  }

  .insert {
    display: inline-flex;
    width: 22px;
    height: 22px;
    flex: none;
    align-items: center;
    align-self: flex-start;
    justify-content: center;
    border-radius: 50%;
    margin: -2px 0;
    background: var(--muted);
    color: var(--secondary);
  }

  .insert:hover {
    color: var(--ink);
  }

  .insert.inserted {
    background: var(--soft);
    color: var(--pink-text);
  }

  footer {
    padding-top: 8px;
    color: var(--secondary);
    font-size: 12px;
  }
</style>
