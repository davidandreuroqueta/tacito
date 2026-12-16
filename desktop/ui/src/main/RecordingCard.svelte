<script lang="ts">
  import { Bell, Square, SquarePen } from "lucide";
  import { tell } from "../lib/bridge";
  import { desktop } from "../lib/desktop.svelte";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { flag, text } from "../lib/read";
  import Bars from "../parts/Bars.svelte";
  import { RECORD } from "../parts/shapes";
  import Icon from "../parts/Icon.svelte";
  import PillButton from "../parts/PillButton.svelte";

  const recording = $derived(desktop.recording);
  let copied = $state(false);

  async function copyNotice(): Promise<void> {
    const notice = t(
      "Heads-up: I am recording this meeting with Tácito to take notes. The recording and the transcript stay on my computer.",
    );
    await navigator.clipboard.writeText(notice);
    copied = true;
    setTimeout(() => (copied = false), 1800);
  }
</script>

<section>
  {#if recording}
    <p class="time digits"><Bars height={11} width={2} /> {duration(desktop.seconds)}</p>
    {#if recording["title"]}<p class="title">{text(recording["title"])}</p>{/if}
    <div class="buttons">
      <PillButton
        text={t("Notes")}
        icon={SquarePen}
        look="quiet"
        size="medium"
        act={() => tell("notes.show")}
      />
      <PillButton
        text={t("Stop")}
        icon={Square}
        look="filled"
        size="medium"
        disabled={flag(recording["stopping"])}
        act={() => tell("record.stop")}
      />
    </div>
    <button
      class="notice"
      title={t("Copies a short notice to paste in the meeting chat")}
      onclick={copyNotice}
    >
      <Icon icon={Bell} size={12} />
      {copied ? t("Copied") : t("Copy recording notice")}
    </button>
  {:else}
    <div class="buttons">
      <PillButton
        text={t("New note")}
        icon={SquarePen}
        look="quiet"
        size="medium"
        act={() => tell("notes.new")}
      />
      <PillButton
        text={t("Record")}
        icon={RECORD}
        look="filled"
        size="medium"
        disabled={!desktop.canRecord}
        act={() => tell("record.start")}
      />
    </div>
  {/if}
</section>

<style>
  section {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 9px;
    border: 1px solid var(--hairline);
    border-radius: 12px;
    background: var(--card);
  }

  .time {
    display: flex;
    align-items: center;
    gap: 7px;
    color: var(--pink-text);
    font-size: 13px;
    font-weight: 600;
  }

  .title {
    display: -webkit-box;
    overflow: hidden;
    color: var(--secondary);
    font-size: 12px;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 2;
    line-clamp: 2;
  }

  .buttons {
    display: grid;
    gap: 6px;
    grid-template-columns: 1fr 1fr;
  }

  .buttons :global(button) {
    gap: 5px;
    padding: 0 6px;
    font-size: 12.5px;
  }

  .notice {
    display: flex;
    align-items: center;
    gap: 5px;
    color: var(--secondary);
    font-size: 11.5px;
  }

  .notice:hover {
    color: var(--ink);
  }
</style>
