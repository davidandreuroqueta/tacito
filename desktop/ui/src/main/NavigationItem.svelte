<script lang="ts">
  import type { IconNode } from "lucide";
  import type { Snippet } from "svelte";
  import Icon from "../parts/Icon.svelte";

  type Properties = {
    text: string;
    icon: IconNode;
    selected: boolean;
    help?: string;
    children?: Snippet;
    act: () => void;
  };
  let { text, icon, selected, help, children, act }: Properties = $props();
</script>

<button class:selected aria-current={selected ? "page" : undefined} title={help} onclick={act}>
  <Icon {icon} size={17} weight={1.7} />
  <span class="ellipsis">{text}</span>
  {@render children?.()}
</button>

<style>
  button {
    display: flex;
    width: 100%;
    height: 32px;
    align-items: center;
    gap: 10px;
    padding: 0 10px;
    border-radius: 8px;
    color: color-mix(in srgb, var(--ink) 78%, transparent);
    font-size: 13.5px;
    text-align: left;
  }

  button:hover:not(.selected) {
    background: color-mix(in srgb, var(--selection) 55%, transparent);
  }

  .selected {
    background: var(--selection);
    color: var(--ink);
    font-weight: 500;
  }

  span {
    flex: 1;
  }
</style>
