<script lang="ts">
  import { AudioLines, Play, Search, Square } from "lucide";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { speakerColor } from "../lib/people";
  import { type Turn, matchingTurns } from "../lib/transcript";
  import EmptyState from "../parts/EmptyState.svelte";
  import Highlighted from "../parts/Highlighted.svelte";
  import Icon from "../parts/Icon.svelte";
  import Problem from "../parts/Problem.svelte";
  import { workspace } from "./workspace.svelte";

  const panel = workspace.panel;
  const turns = $derived(matchingTurns(workspace.turns, workspace.transcriptQuery));
  const key = (turn: Turn) => `turn-${turn.index}`;

  function toggle(turn: Turn): void {
    if (panel.playing === key(turn)) panel.stop();
    else panel.playTurn(turn, key(turn));
  }
</script>

<div class="tab">
  {#if workspace.turns.length > 0}
    <label class="field">
      <Icon icon={Search} size={14} />
      <input
        bind:value={workspace.transcriptQuery}
        placeholder={t("Search the transcript")}
        aria-label={t("Search the transcript")}
      />
      {#if workspace.transcriptQuery}<span class="digits">{t("%lld turns", turns.length)}</span>{/if}
    </label>
  {/if}
  {#if panel.error}<div class="problem"><Problem text={panel.error} /></div>{/if}
  <ol>
    {#each turns as turn (turn.index)}
      {@const playing = panel.playing === key(turn)}
      <li>
        <p class="speaker">
          <i style:background="var(--speaker-{speakerColor(turn.speaker, turn.own)})"></i>
          {turn.speaker}
          <button class="digits" class:playing title={t("Listen from here")} onclick={() => toggle(turn)}>
            <Icon icon={playing ? Square : Play} size={8} filled />
            {duration(turn.start)}
          </button>
        </p>
        <p class="said selectable"><Highlighted text={turn.text} query={workspace.transcriptQuery} /></p>
      </li>
    {:else}
      {#if workspace.turns.length === 0}
        <EmptyState
          icon={AudioLines}
          title={t("No transcript yet")}
          text={t("It appears here when the meeting is transcribed, on this computer.")}
        />
      {:else}
        <p class="none" role="status">{t("No results for “%@”", workspace.transcriptQuery)}</p>
      {/if}
    {/each}
  </ol>
</div>

<style>
  .tab {
    --side: max(40px, calc(50% - 410px));

    display: flex;
    height: 100%;
    flex-direction: column;
  }

  label {
    display: flex;
    height: 32px;
    flex: none;
    align-items: center;
    gap: 8px;
    padding: 0 12px;
    border-radius: 9px;
    margin: 16px var(--side) 4px;
    background: var(--chip);
    color: var(--secondary);
    font-size: 12px;
  }

  input {
    flex: 1;
    color: var(--ink);
    font-size: 13.5px;
  }

  .problem {
    padding: 8px var(--side) 0;
  }

  ol {
    display: flex;
    min-height: 0;
    flex: 1;
    flex-direction: column;
    gap: 18px;
    overflow-y: auto;
    padding: 18px var(--side);
  }

  li {
    contain-intrinsic-size: auto 60px;
    content-visibility: auto;
  }

  .speaker {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 13px;
    font-weight: 550;
  }

  i {
    width: 10px;
    height: 10px;
    border-radius: 50%;
  }

  button {
    display: inline-flex;
    height: 20px;
    align-items: center;
    gap: 4px;
    padding: 0 7px;
    border-radius: 10px;
    background: var(--chip);
    color: var(--secondary);
    font-size: 12px;
    font-weight: 400;
  }

  button:hover {
    color: var(--ink);
  }

  .playing,
  .playing:hover {
    background: var(--strong);
    color: var(--on-strong);
  }

  .none {
    color: var(--secondary);
  }

  .said {
    padding-top: 5px;
    font-size: 14.5px;
    line-height: 1.36;
  }
</style>
