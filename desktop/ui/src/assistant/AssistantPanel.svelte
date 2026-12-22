<script lang="ts">
  import { PanelRight, RefreshCw, SquarePen } from "lucide";
  import { tick } from "svelte";
  import { shortCount } from "../lib/assistant";
  import { t } from "../lib/l10n";
  import { smooth } from "../lib/motion";
  import { workspace } from "../main/workspace.svelte";
  import Icon from "../parts/Icon.svelte";
  import IconButton from "../parts/IconButton.svelte";
  import Spinner from "../parts/Spinner.svelte";
  import Bubble from "./Bubble.svelte";
  import Composer from "./Composer.svelte";
  import { aboutOne, general } from "./questions";

  const chat = workspace.chat;
  const meeting = $derived(workspace.scope ? workspace.header.title : undefined);
  const suggestions = $derived(meeting && chat.scoped ? aboutOne() : general());
  const folder = $derived(chat.scoped ? workspace.scope : undefined);
  let list = $state<HTMLElement>();

  $effect(() => {
    if (chat.messages.length + Number(chat.thinking) === 0) return;
    void tick().then(() => list?.scrollTo({ top: list.scrollHeight, behavior: smooth() }));
  });
</script>

<aside>
  <header>
    <h2>{t("Ask Tácito")}</h2>
    <IconButton
      icon={SquarePen}
      size={15}
      box={26}
      help={t("New chat")}
      disabled={chat.messages.length === 0}
      act={() => chat.restart()}
    />
    <IconButton
      icon={PanelRight}
      size={16}
      box={26}
      help={t("Hide (Ctrl+J)")}
      act={() => workspace.toggleAssistant(false)}
    />
  </header>
  <div class="list" role="log" aria-label={t("Ask Tácito")} bind:this={list}>
    {#if chat.messages.length === 0}
      <section>
        <h3>{t("Ready when you need me…")}</h3>
        <p>
          {t(
            "I answer from your meetings: transcripts, notes, summaries and open tasks. The text I need goes to the AI you chose in Settings.",
          )}
        </p>
        {#each suggestions as question (question)}
          <button onclick={() => chat.ask(question, folder)}>{question}</button>
        {/each}
      </section>
    {/if}
    {#each chat.messages as message (message.id)}
      <Bubble {message} open={(source) => void workspace.open(source.folder)} />
    {/each}
    {#if chat.thinking}
      <p class="thinking"><Spinner /> {t("Reading your meetings…")}</p>
    {:else if chat.info}
      <div class="session" title={t("Follow-up questions reuse the same session and only send what is new.")}>
        {#if chat.info.reset}
          <p>
            <Icon icon={RefreshCw} size={12} />
            {t("I started a fresh conversation so the context does not keep growing.")}
          </p>
        {/if}
        <p>
          {t(
            "Same conversation · %lld questions · %@ characters of context",
            chat.info.turns,
            shortCount(chat.info.characters),
          )}
        </p>
      </div>
    {/if}
  </div>
  <Composer {chat} {meeting} send={() => void chat.send(folder)} />
</aside>

<style>
  aside {
    display: flex;
    width: 380px;
    flex: none;
    flex-direction: column;
    border-left: 1px solid var(--hairline);
  }

  header {
    display: flex;
    height: 45px;
    flex: none;
    align-items: center;
    gap: 8px;
    padding: 0 14px 0 16px;
    border-bottom: 1px solid var(--hairline);
  }

  h2 {
    flex: 1;
    font-size: 14px;
    font-weight: 550;
  }

  .list {
    display: flex;
    min-height: 0;
    flex: 1;
    flex-direction: column;
    gap: 16px;
    overflow-y: scroll;
    padding: 16px calc(16px - var(--gutter)) 16px 16px;
  }

  .list > :global(*) {
    flex: none;
  }

  section {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }

  h3 {
    font-size: 15px;
    font-weight: 550;
  }

  section p {
    padding: 6px 0 10px;
    color: var(--secondary);
    font-size: 12.5px;
  }

  section button {
    padding: 6px 10px;
    border: 1px solid var(--hairline);
    border-radius: 10px;
    font-size: 12.5px;
    text-align: left;
  }

  section button:hover {
    background: var(--chip);
  }

  .thinking {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--secondary);
    font-size: 12.5px;
  }

  .session {
    display: flex;
    flex-direction: column;
    gap: 4px;
    color: var(--secondary);
    font-size: 11.5px;
  }

  .session p {
    display: flex;
    gap: 5px;
  }
</style>
