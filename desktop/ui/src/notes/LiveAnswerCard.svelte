<script lang="ts">
  import { Check } from "lucide";
  import { duration } from "../lib/format";
  import { t } from "../lib/l10n";
  import { type LiveAnswer, answerKey, answerMeta, answerTitle } from "../lib/live";
  import Card from "../parts/Card.svelte";
  import Icon from "../parts/Icon.svelte";
  import LinkText from "../parts/LinkText.svelte";
  import MarkdownLines from "../parts/MarkdownLines.svelte";
  import type { Notebook } from "./notebook.svelte";

  let { notebook, answer }: { notebook: Notebook; answer: LiveAnswer } = $props();
</script>

<Card>
  <header>
    <h2>{answerTitle(answer)}</h2>
    <span class="digits ellipsis">{answerMeta(answer)}</span>
  </header>
  <MarkdownLines markdown={answer.answer} />
  <footer>
    <span class="digits">{answer.at === undefined ? "" : t("Minute %@", duration(answer.at))}</span>
    {#if notebook.inserted.has(answerKey(answer))}
      <b><Icon icon={Check} size={12} weight={3.2} />{t("In notes")}</b>
    {:else}
      <LinkText text={t("Insert into notes")} act={() => notebook.insertAnswer(answer)} />
    {/if}
  </footer>
</Card>

<style>
  header {
    display: flex;
    align-items: baseline;
    gap: 8px;
    padding-bottom: 6px;
  }

  h2 {
    font-size: 14px;
    font-weight: 600;
  }

  header span {
    flex: 1;
    min-width: 60px;
  }

  span {
    color: var(--secondary);
    font-size: 12px;
  }

  footer {
    display: flex;
    min-height: 25px;
    align-items: center;
    justify-content: space-between;
    padding-top: 8px;
    border-top: 1px solid var(--border);
    margin-top: 8px;
  }

  b {
    display: inline-flex;
    height: 22px;
    align-items: center;
    gap: 4px;
    padding: 0 8px;
    border-radius: 11px;
    background: var(--soft);
    color: var(--pink-text);
    font-size: 12.5px;
    font-weight: 600;
  }
</style>
