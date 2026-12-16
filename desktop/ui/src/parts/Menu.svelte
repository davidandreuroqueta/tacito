<script lang="ts">
  import type { IconNode } from "lucide";
  import IconButton from "./IconButton.svelte";

  type Choice = { text: string; act: () => void };
  type Properties = { icon: IconNode; help: string; choices: Choice[]; note?: string; opened?: () => void };
  let { icon, help, choices, note, opened }: Properties = $props();
  let open = $state(false);
  let root = $state<HTMLElement>();

  function toggle(): void {
    open = !open;
    if (open) opened?.();
  }

  function choose(choice: Choice): void {
    open = false;
    choice.act();
  }

  function outside(event: Event): void {
    if (open && !root?.contains(event.target as Node)) open = false;
  }
</script>

<svelte:window onpointerdown={outside} onkeydown={(event) => event.key === "Escape" && (open = false)} />

<span bind:this={root}>
  <IconButton {icon} {help} pressed={open} act={toggle} />
  {#if open}
    <ul role="menu">
      {#if note}<li class="note">{note}</li>{/if}
      {#each choices as choice, index (index)}
        <li><button role="menuitem" onclick={() => choose(choice)}>{choice.text}</button></li>
      {/each}
    </ul>
  {/if}
</span>

<style>
  span {
    position: relative;
    flex: none;
  }

  ul {
    position: absolute;
    z-index: 5;
    top: calc(100% + 4px);
    right: 0;
    min-width: 180px;
    max-height: 320px;
    overflow-y: auto;
    padding: 5px;
    border: 1px solid var(--border);
    border-radius: 10px;
    background: var(--card);
    box-shadow: 0 8px 28px rgb(0 0 0 / 16%);
    color: var(--ink);
  }

  button,
  .note {
    width: 100%;
    padding: 6px 9px;
    border-radius: 6px;
    font-size: 12.5px;
    text-align: left;
    white-space: nowrap;
  }

  .note {
    color: var(--secondary);
  }

  button:hover,
  button:focus-visible {
    background: var(--selection);
    outline: none;
  }
</style>
