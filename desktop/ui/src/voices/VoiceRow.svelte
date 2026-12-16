<script lang="ts">
  import { CirclePlay, CircleStop, UserRoundPlus } from "lucide";
  import { t } from "../lib/l10n";
  import { type Voice, sourceLabel, spoken } from "../lib/voices";
  import IconButton from "../parts/IconButton.svelte";
  import Menu from "../parts/Menu.svelte";
  import { naming } from "./naming.svelte";

  let { voice }: { voice: Voice } = $props();
  const playing = $derived(naming.playing === voice.id);
  const choices = $derived(
    naming.invitees.map((name) => ({ text: name, act: () => (naming.typed[voice.id] = name) })),
  );
</script>

<div>
  <span class="play">
    <IconButton
      icon={playing ? CircleStop : CirclePlay}
      size={22}
      help={playing ? t("Stop") : t("Listen to a few seconds of this voice")}
      act={() => void naming.play(voice)}
    />
  </span>
  <div class="who">
    <p>
      <input
        placeholder={voice.id}
        aria-label={voice.id}
        disabled={naming.saving}
        bind:value={naming.typed[voice.id]}
      />
      {#if choices.length > 0 && !naming.saving}
        <Menu icon={UserRoundPlus} help={t("Choose among the meeting's invitees")} {choices} />
      {/if}
    </p>
    <small>{t("%@ · %@ speaking · %@", voice.id, spoken(voice.seconds), sourceLabel(voice))}</small>
  </div>
</div>

<style>
  div {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 12px;
  }

  .play {
    color: var(--pink);
  }

  .who {
    display: block;
    flex: 1;
    padding: 0;
  }

  p {
    display: flex;
    align-items: center;
    gap: 4px;
  }

  input {
    height: 26px;
    flex: 1;
    padding: 0 8px;
    border: 1px solid var(--border);
    border-radius: 7px;
    background: var(--background);
    font-size: 13px;
  }

  input:focus {
    border-color: color-mix(in srgb, var(--ink) 30%, transparent);
  }

  small {
    display: block;
    padding-top: 4px;
    color: var(--secondary);
    font-size: 11px;
  }
</style>
