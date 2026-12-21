<script lang="ts">
  import type { IconNode } from "lucide";
  import { ArrowUp, Clock, List, MessageCircleQuestionMark } from "lucide";
  import { t } from "../lib/l10n";
  import { type LiveMode, SHORTCUTS, answerKey, modeTitle, panelIsEmpty } from "../lib/live";
  import CardRow from "../meeting/CardRow.svelte";
  import Bars from "../parts/Bars.svelte";
  import Empty from "../parts/Empty.svelte";
  import Icon from "../parts/Icon.svelte";
  import LiveAnswerCard from "./LiveAnswerCard.svelte";
  import LivePanelCard from "./LivePanelCard.svelte";
  import MentionCard from "./MentionCard.svelte";
  import type { Notebook } from "./notebook.svelte";
  import ThinkingCard from "./ThinkingCard.svelte";
  import WarningCard from "./WarningCard.svelte";

  let { notebook }: { notebook: Notebook } = $props();
  const panel = $derived(notebook.panel);
  const idle = $derived(
    panel.answers.length === 0 && !notebook.thinking && !notebook.liveError && !notebook.hasPassiveLive,
  );
  const icons: Record<LiveMode, IconNode> = {
    summary: List,
    minute: Clock,
    five: Clock,
    questions: MessageCircleQuestionMark,
    free: MessageCircleQuestionMark,
  };

  function send(event: SubmitEvent): void {
    event.preventDefault();
    const question = notebook.question.trim();
    if (!question || notebook.thinking) return;
    void notebook.ask("free", question);
    notebook.question = "";
  }
</script>

<div class="view">
  <div class="scroll">
    {#if notebook.mention}
      <MentionCard mention={notebook.mention} close={() => (notebook.mention = undefined)} />
    {/if}
    {#if notebook.livePanel && !panelIsEmpty(notebook.livePanel)}
      <LivePanelCard {notebook} panel={notebook.livePanel} />
    {/if}
    {#if panel.liveCards.length > 0}<CardRow cards={panel.liveCards} />{/if}
    {#if notebook.recording}
      <div class="grid">
        {#each SHORTCUTS as mode (mode)}
          {@const busy = notebook.thinking?.mode === mode}
          <button
            class:busy
            disabled={notebook.thinking !== undefined}
            onclick={() => void notebook.ask(mode)}
          >
            {#if busy}
              <Bars height={13} width={2.5} />
            {:else}
              <span class="icon"><Icon icon={icons[mode]} size={15} weight={1.9} /></span>
            {/if}
            <span class="ellipsis">{modeTitle(mode)}</span>
          </button>
        {/each}
      </div>
    {/if}
    {#if notebook.thinking}
      <ThinkingCard asking={notebook.thinking} seconds={notebook.seconds} />
    {/if}
    <div class="answers" role="log" aria-label={t("Answers")}>
      {#if notebook.liveError}
        <WarningCard title={notebook.liveError.title} text={notebook.liveError.text} />
      {/if}
      {#each panel.answers as answer (answerKey(answer))}
        <LiveAnswerCard {notebook} {answer} />
      {/each}
      {#if idle}
        <Empty
          title={notebook.recording ? t("Ask whenever you need") : t("No answers")}
          text={t("Answers come from what was said up to that moment. Nothing appears on its own.")}
        />
      {/if}
    </div>
  </div>
  {#if notebook.recording}
    <form onsubmit={send}>
      <fieldset class="field">
        <input
          type="text"
          bind:value={notebook.question}
          placeholder={t("Ask about what was said so far…")}
          aria-label={t("Free question")}
        />
        <button
          class="send"
          aria-label={t("Ask")}
          disabled={!notebook.question.trim() || notebook.thinking !== undefined}
        >
          <Icon icon={ArrowUp} size={16} weight={2.6} />
        </button>
      </fieldset>
    </form>
  {/if}
</div>

<style>
  .view {
    display: flex;
    height: 100%;
    flex-direction: column;
  }

  .scroll {
    display: flex;
    min-height: 0;
    flex: 1;
    flex-direction: column;
    gap: 10px;
    overflow-y: scroll;
    padding: 14px calc(14px - var(--gutter)) 10px 14px;
  }

  .scroll > :global(*) {
    flex: none;
  }

  .answers {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }

  .grid {
    display: grid;
    gap: 7px;
    grid-template-columns: 1fr 1fr;
  }

  .grid button {
    display: flex;
    height: 38px;
    min-width: 0;
    align-items: center;
    gap: 8px;
    padding: 0 10px;
    border: 1px solid var(--border);
    border-radius: 14px;
    background: var(--card);
    font-size: 13px;
    font-weight: 650;
  }

  .grid button:hover:not(:disabled) {
    border-color: var(--secondary);
  }

  .grid button:disabled:not(.busy) {
    opacity: 0.45;
  }

  .grid .busy {
    border-color: transparent;
    background: var(--strong);
    color: var(--on-strong);
  }

  .icon {
    color: var(--secondary);
  }

  form {
    padding: 6px 14px 12px;
  }

  fieldset {
    display: flex;
    height: 40px;
    align-items: center;
    gap: 8px;
    padding: 0 5px 0 14px;
    border: 0;
    border-radius: 20px;
    margin: 0;
    background: var(--card);
    box-shadow:
      inset 0 0 0 1px var(--border),
      0 4px 14px rgb(22 22 29 / 7%);
  }

  input {
    flex: 1;
  }

  .send {
    display: inline-flex;
    width: 30px;
    height: 30px;
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 50%;
    background: var(--strong);
    color: var(--on-strong);
  }

  .send:disabled {
    opacity: 0.35;
  }
</style>
