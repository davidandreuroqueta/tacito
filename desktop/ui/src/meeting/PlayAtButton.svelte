<script lang="ts">
  import { Play } from "lucide";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { audioStart } from "../lib/transcript";
  import Bars from "../parts/Bars.svelte";
  import Icon from "../parts/Icon.svelte";
  import type { MeetingPanel } from "./panel.svelte";

  type Properties = { at: number; key: string; panel: MeetingPanel };
  let { at, key, panel }: Properties = $props();
  const playing = $derived(panel.playing === key);
  const help = $derived(playing ? t("Stop") : t("Listen from %@", duration(audioStart(at))));
  const label = $derived(playing ? t("Playing. Press to stop") : t("Listen from minute %@", duration(at)));
</script>

<button
  class="digits"
  class:playing
  title={help}
  aria-label={label}
  onclick={() => (playing ? panel.stop() : panel.playAt(at, key))}
>
  {duration(at)}
  {#if playing}
    <Bars color="var(--on-strong)" height={9} width={2} />
  {:else}
    <Icon icon={Play} size={9} filled />
  {/if}
</button>

<style>
  button {
    display: inline-flex;
    height: 22px;
    flex: none;
    align-items: center;
    gap: 5px;
    padding: 0 7px 0 8px;
    border-radius: 11px;
    background: var(--muted);
    color: var(--secondary);
    font-size: 12px;
    font-weight: 550;
  }

  button:hover:not(.playing) {
    color: var(--ink);
  }

  .playing {
    background: var(--strong);
    color: var(--on-strong);
  }
</style>
