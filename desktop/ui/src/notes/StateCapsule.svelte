<script lang="ts">
  import { Check, AudioLines } from "lucide";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { mentionChip } from "../lib/live";
  import Bars from "../parts/Bars.svelte";
  import Icon from "../parts/Icon.svelte";
  import type { Notebook } from "./notebook.svelte";

  let { notebook }: { notebook: Notebook } = $props();
  const mention = $derived(notebook.namedMention);
  const quiet = "color-mix(in srgb, var(--secondary) 50%, transparent)";
</script>

{#if notebook.state === "recording" && mention}
  <button
    class="named digits"
    title={t("Show the sentence in Live")}
    onclick={() => notebook.showMention(mention)}
  >
    <Icon icon={AudioLines} size={13} weight={2.6} />{mentionChip(mention)}
  </button>
{:else if notebook.state === "recording"}
  <span class="recording digits" role="status" aria-label={t("Recording, %@", duration(notebook.seconds))}>
    <Bars />{duration(notebook.seconds)}
  </span>
{:else if notebook.state === "finished"}
  <span class="finished"><Icon icon={Check} size={13} weight={3.2} />{t("Finished")}</span>
{:else}
  <span class="loose"><Bars color={quiet} still />{t("Note")}</span>
{/if}

<style>
  span,
  button {
    display: inline-flex;
    height: 26px;
    flex: none;
    align-items: center;
    gap: 7px;
    padding: 0 10px 0 9px;
    border-radius: 13px;
    font-size: 12px;
    font-weight: 650;
  }

  .recording {
    background: var(--soft);
    color: var(--pink-text);
    font-size: 13px;
  }

  .finished {
    gap: 6px;
    padding: 0 10px;
    background: var(--muted);
  }

  .loose {
    border: 1.5px solid var(--border);
    color: var(--secondary);
  }

  .named {
    gap: 6px;
    background: var(--pink-fill);
    color: #ffffff;
    font-size: 12.5px;
  }
</style>
