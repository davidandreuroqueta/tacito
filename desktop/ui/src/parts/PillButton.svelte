<script lang="ts">
  import type { IconNode } from "lucide";
  import Icon from "./Icon.svelte";
  import Spinner from "./Spinner.svelte";

  type Properties = {
    text: string;
    icon?: IconNode | undefined;
    look?: "filled" | "outline" | "quiet";
    size?: "small" | "medium";
    busy?: boolean;
    disabled?: boolean;
    submit?: boolean;
    act?: () => void;
  };
  let {
    text,
    icon,
    look = "outline",
    size = "small",
    busy = false,
    disabled = false,
    submit = false,
    act,
  }: Properties = $props();
</script>

<button
  type={submit ? "submit" : "button"}
  class="{look} {size}"
  onclick={act}
  disabled={busy || disabled}
  class:busy
>
  {#if busy}
    <Spinner size={11} />
  {:else if icon}
    <Icon {icon} size={size === "small" ? 13 : 14} weight={2.1} />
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
    height: 28px;
    padding: 0 12px;
    border: 1px solid transparent;
    border-radius: 18px;
    font-size: 12.5px;
    font-weight: 550;
  }

  .medium {
    height: 30px;
    font-size: 13px;
  }

  .outline {
    border-color: var(--hairline);
    background: var(--card);
  }

  .filled {
    background: var(--strong);
    color: var(--on-strong);
  }

  .quiet {
    background: var(--chip);
  }

  button:hover:not(:disabled) {
    filter: brightness(0.97);
  }

  .filled:hover:not(:disabled) {
    filter: opacity(0.88);
  }

  button:disabled:not(.busy) {
    opacity: 0.45;
  }
</style>
