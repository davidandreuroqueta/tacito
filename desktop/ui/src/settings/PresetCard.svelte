<script lang="ts">
  import { Cloud, Monitor, Server, UserRoundCheck } from "lucide";
  import { type Preset, presetDetail, presetName, presetPlace } from "../lib/settings";
  import { DONE } from "../parts/shapes";
  import Icon from "../parts/Icon.svelte";
  import { settings } from "./settings.svelte";

  let { preset }: { preset: Preset } = $props();
  const chosen = $derived(settings.preset?.id === preset.id);
  const icon = $derived(
    preset.id === "custom"
      ? Server
      : { subscription: UserRoundCheck, cloud: Cloud, local: Monitor }[preset.place],
  );
</script>

<button
  class:chosen
  aria-pressed={chosen}
  disabled={settings.saving.has("llm.provider")}
  onclick={() => !chosen && void settings.choose(preset)}
>
  <span class="icon"><Icon {icon} size={18} weight={1.8} /></span>
  <span class="text">
    <b>{presetName(preset)}</b>
    <small class="place" class:local={preset.place === "local"}>{presetPlace(preset)}</small>
    <small>{presetDetail(preset)}</small>
  </span>
  {#if chosen}<span class="check"><Icon icon={DONE} size={16} /></span>{/if}
</button>

<style>
  button {
    position: relative;
    display: flex;
    min-height: 96px;
    align-items: flex-start;
    gap: 10px;
    padding: 12px;
    border-radius: 12px;
    background: var(--card);
    box-shadow: inset 0 0 0 1px var(--hairline);
    text-align: left;
  }

  button:hover:not(.chosen) {
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--ink) 25%, transparent);
  }

  .chosen {
    box-shadow: inset 0 0 0 1.5px var(--ink);
  }

  .icon {
    display: flex;
    width: 32px;
    height: 32px;
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 8px;
    background: var(--chip);
  }

  .chosen .icon {
    background: var(--strong);
    color: var(--on-strong);
  }

  .text {
    display: flex;
    min-width: 0;
    flex: 1;
    flex-direction: column;
    gap: 3px;
  }

  b {
    font-size: 13.5px;
    font-weight: 500;
  }

  small {
    color: var(--secondary);
    font-size: 12px;
  }

  .place {
    font-size: 11.5px;
    font-weight: 500;
  }

  .local {
    color: var(--green);
  }

  .check {
    position: absolute;
    top: 11px;
    right: 11px;
  }
</style>
