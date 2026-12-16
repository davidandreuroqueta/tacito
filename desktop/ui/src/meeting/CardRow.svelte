<script lang="ts">
  import { ArrowUpRight } from "lucide";
  import { tell } from "../lib/bridge";
  import { type Card, cardKey } from "../lib/cards";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import Icon from "../parts/Icon.svelte";

  let { cards }: { cards: Card[] } = $props();
</script>

{#snippet tile(card: Card)}
  <span class="top">
    <code class="ellipsis">{card.id}</code>
    {#if card.at !== undefined}<span class="digits">{duration(card.at)}</span>{/if}
    {#if card.url}<Icon icon={ArrowUpRight} size={12} weight={2.8} />{/if}
  </span>
  {#if card.state === "error"}
    <span class="quiet">{card.subtitle ?? t("No data")}</span>
  {:else if card.state === "ok"}
    {#if card.title}<strong>{card.title}</strong>{/if}
    {#if card.subtitle}<span class="quiet ellipsis">{card.subtitle}</span>{/if}
    {#each card.fields as field, index (index)}
      <span class="field digits ellipsis"><i>{field.label}</i> <b>{field.value}</b></span>
    {/each}
  {/if}
{/snippet}

<div class="row">
  {#each cards as card (cardKey(card))}
    {#if card.url}
      <button class="tile" title={t("Open")} onclick={() => tell("open.url", { url: card.url })}>
        {@render tile(card)}
      </button>
    {:else}
      <div class="tile">{@render tile(card)}</div>
    {/if}
  {/each}
</div>

<style>
  .row {
    display: flex;
    align-items: flex-start;
    gap: 8px;
    overflow-x: auto;
    padding: 1px 0;
    scrollbar-width: none;
  }

  .tile {
    display: flex;
    width: 208px;
    flex: none;
    flex-direction: column;
    gap: 3px;
    padding: 8px 10px;
    border: 1px solid var(--border);
    border-radius: 14px;
    background: var(--card);
    text-align: left;
  }

  button.tile:hover {
    border-color: var(--secondary);
  }

  .top {
    display: flex;
    align-items: center;
    gap: 6px;
    color: var(--secondary);
    font-size: 11px;
  }

  code {
    flex: 1;
    font-family: ui-monospace, "Cascadia Mono", "DejaVu Sans Mono", monospace;
    font-size: 10.5px;
    font-weight: 550;
  }

  strong {
    font-size: 12.5px;
    font-weight: 650;
  }

  .quiet {
    color: var(--secondary);
    font-size: 11.5px;
  }

  .field {
    font-size: 12px;
  }

  i {
    color: var(--secondary);
    font-style: normal;
  }

  b {
    font-weight: 650;
  }
</style>
