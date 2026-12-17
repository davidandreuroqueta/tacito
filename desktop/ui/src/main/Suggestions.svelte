<script lang="ts">
  import { Sparkle } from "lucide";
  import { general } from "../assistant/questions";
  import Icon from "../parts/Icon.svelte";
  import { workspace } from "./workspace.svelte";

  function ask(question: string): void {
    workspace.toggleAssistant(true);
    workspace.chat.ask(question);
  }
</script>

<div>
  {#each general() as question (question)}
    <button onclick={() => ask(question)} disabled={workspace.chat.thinking}>
      <Icon icon={Sparkle} size={12} filled />
      <span class="ellipsis">{question}</span>
    </button>
  {/each}
</div>

<style>
  div {
    display: flex;
    gap: 8px;
  }

  button {
    display: inline-flex;
    min-width: 0;
    height: 32px;
    align-items: center;
    gap: 6px;
    padding: 0 12px;
    border: 1px solid var(--hairline);
    border-radius: 16px;
    background: var(--card);
    font-size: 12.5px;
  }

  button:hover:not(:disabled) {
    background: var(--chip);
  }

  button:disabled {
    opacity: 0.5;
  }
</style>
