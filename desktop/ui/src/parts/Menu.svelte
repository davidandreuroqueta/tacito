<script lang="ts">
  import type { IconNode } from "lucide";
  import { tick } from "svelte";
  import { rove } from "../lib/keys";
  import IconButton from "./IconButton.svelte";

  type Choice = { text: string; act: () => void };
  type Properties = { icon: IconNode; help: string; choices: Choice[]; note?: string; opened?: () => void };
  let { icon, help, choices, note, opened }: Properties = $props();
  let open = $state(false);
  let root = $state<HTMLElement>();

  function toggle(): void {
    open = !open;
    if (!open) return;
    opened?.();
    void tick().then(() => root?.querySelector<HTMLElement>('[role="menuitem"]')?.focus());
  }

  function leave(): void {
    open = false;
    root?.querySelector("button")?.focus();
  }

  function choose(choice: Choice): void {
    open = false;
    choice.act();
  }

  function outside(event: Event): void {
    if (open && !root?.contains(event.target as Node)) open = false;
  }

  function keys(event: KeyboardEvent): void {
    if (event.key === "Tab") leave();
    else rove(event);
  }
</script>

<svelte:window onpointerdown={outside} onkeydown={(event) => event.key === "Escape" && open && leave()} />

<span bind:this={root}>
  <IconButton {icon} {help} expanded={open} act={toggle} />
  {#if open}
    <ul role="menu" aria-label={help}>
      {#if note}<li class="note" role="none">{note}</li>{/if}
      {#each choices as choice, index (index)}
        <li role="none">
          <button type="button" role="menuitem" tabindex="-1" onkeydown={keys} onclick={() => choose(choice)}>
            {choice.text}
          </button>
        </li>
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
    outline-offset: -2px;
  }
</style>
