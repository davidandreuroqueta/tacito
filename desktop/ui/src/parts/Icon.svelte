<script lang="ts">
  import type { IconNode } from "lucide";

  type Properties = { icon: IconNode; size?: number; weight?: number; filled?: boolean };
  let { icon, size = 16, weight = 2, filled = false }: Properties = $props();
</script>

<svg
  width={size}
  height={size}
  viewBox="0 0 24 24"
  fill={filled ? "currentColor" : "none"}
  stroke="currentColor"
  stroke-width={weight}
  stroke-linecap="round"
  stroke-linejoin="round"
  aria-hidden="true"
>
  {#each icon as [tag, attributes], index (index)}
    <svelte:element this={tag} {...attributes} />
  {/each}
</svg>

<style>
  svg {
    display: block;
    flex: none;
  }
</style>
