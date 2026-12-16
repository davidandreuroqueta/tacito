<script lang="ts">
  import { MessageSquareText } from "lucide";
  import type { Message, Source } from "../lib/assistant";
  import { shortDate } from "../lib/format";
  import Icon from "../parts/Icon.svelte";
  import Logo from "../parts/Logo.svelte";
  import MarkdownLines from "../parts/MarkdownLines.svelte";
  import Problem from "../parts/Problem.svelte";

  let { message, open }: { message: Message; open: (source: Source) => void } = $props();
</script>

{#if message.role === "user"}
  <p class="mine selectable">{message.text}</p>
{:else if message.role === "failure"}
  <Problem text={message.text} />
{:else}
  <article>
    <h3><Logo size={16} /> Tácito</h3>
    <MarkdownLines markdown={message.text} />
    {#each message.sources as source (source.folder)}
      <button onclick={() => open(source)}>
        <Icon icon={MessageSquareText} size={12} />
        <span class="ellipsis">{source.title}</span>
        <small>{shortDate(source.date)}</small>
      </button>
    {/each}
  </article>
{/if}

<style>
  .mine {
    align-self: flex-end;
    padding: 8px 12px;
    border-radius: 14px;
    margin-left: 40px;
    background: var(--selection);
    overflow-wrap: anywhere;
    white-space: pre-wrap;
  }

  article {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 6px;
    padding: 11px;
    border: 1px solid var(--hairline);
    border-radius: 14px;
    background: var(--card);
  }

  h3 {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 12.5px;
    font-weight: 500;
  }

  button {
    display: inline-flex;
    max-width: 100%;
    height: 24px;
    align-items: center;
    gap: 6px;
    padding: 0 8px;
    border: 1px solid var(--hairline);
    border-radius: 12px;
    font-size: 12px;
  }

  button:hover {
    background: var(--chip);
  }

  small {
    flex: none;
    color: var(--secondary);
    font-size: 11.5px;
  }
</style>
