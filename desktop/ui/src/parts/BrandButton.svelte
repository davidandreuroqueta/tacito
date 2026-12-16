<script lang="ts">
  import type { IconNode } from "lucide";
  import Bars from "./Bars.svelte";
  import Icon from "./Icon.svelte";

  type Properties = {
    text: string;
    icon?: IconNode | undefined;
    look?: "ink" | "secondary" | "plain";
    busy?: boolean;
    disabled?: boolean;
    act: () => void;
  };
  let { text, icon, look = "ink", busy = false, disabled = false, act }: Properties = $props();
</script>

<button class={look} onclick={act} disabled={busy || disabled} class:busy>
  {#if busy}
    <Bars color={look === "ink" ? "var(--on-strong)" : "var(--pink)"} height={11} width={2} />
  {:else if icon}
    <Icon {icon} size={14} weight={2.3} />
  {/if}
  <span class="ellipsis">{text}</span>
</button>

<style>
  button {
    display: inline-flex;
    max-width: 100%;
    flex: none;
    align-items: center;
    justify-content: center;
    gap: 6px;
    height: 32px;
    padding: 0 12px;
    border: 1px solid transparent;
    border-radius: 10px;
    color: var(--ink);
    font-size: 13px;
    font-weight: 600;
  }

  .ink {
    background: var(--strong);
    color: var(--on-strong);
  }

  .secondary {
    border-color: var(--border);
    background: var(--card);
  }

  button:hover:not(:disabled) {
    filter: brightness(0.95);
  }

  .ink:hover:not(:disabled) {
    filter: opacity(0.88);
  }

  button:disabled:not(.busy) {
    opacity: 0.45;
  }
</style>
