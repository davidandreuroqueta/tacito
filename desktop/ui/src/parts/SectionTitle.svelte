<script lang="ts">
  import type { Snippet } from "svelte";

  type Properties = { title: string; meta?: string | undefined; children?: Snippet };
  let { title, meta, children }: Properties = $props();
</script>

<header>
  <h2>{title}</h2>
  {#if meta}<span class="meta ellipsis">{meta}</span>{/if}
  <span class="space"></span>
  {@render children?.()}
</header>

<style>
  header {
    display: flex;
    align-items: baseline;
    gap: 8px;
    padding-bottom: 7px;
  }

  h2 {
    flex: none;
    font-size: 14px;
    font-weight: 650;
  }

  .meta {
    color: var(--secondary);
    font-size: 12px;
  }

  .space {
    flex: 1;
  }
</style>
