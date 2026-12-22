<script lang="ts">
  import { ChevronsUpDown } from "lucide";
  import Icon from "./Icon.svelte";

  type Properties = {
    title: string;
    choices: string[];
    selected: number | undefined;
    placeholder?: string;
    choose: (index: number) => void;
  };
  let { title, choices, selected, placeholder = "", choose }: Properties = $props();
</script>

<span>
  <select
    {title}
    aria-label={title}
    class:empty={selected === undefined}
    value={selected ?? -1}
    onchange={(event) => choose(Number(event.currentTarget.value))}
  >
    {#if selected === undefined}<option value={-1} disabled hidden>{placeholder}</option>{/if}
    {#each choices as choice, index (index)}<option value={index}>{choice}</option>{/each}
  </select>
  <Icon icon={ChevronsUpDown} size={12} weight={2.4} />
</span>

<style>
  span {
    position: relative;
    display: block;
    min-width: 0;
  }

  span > :global(svg) {
    position: absolute;
    right: 8px;
    bottom: 6px;
    pointer-events: none;
  }

  select {
    width: 100%;
    height: 24px;
    padding: 0 26px 0 9px;
    border-radius: 7px;
    appearance: none;
    background: rgb(var(--shade) / 8%);
    font-size: 11.5px;
    text-overflow: ellipsis;
  }

  .empty {
    color: var(--secondary);
  }

  option {
    background: var(--card);
    color: var(--ink);
  }
</style>
