<script lang="ts">
  import type { Snippet } from "svelte";

  type Properties = { title: string; subtitle?: string | undefined; children?: Snippet };
  let { title, subtitle, children }: Properties = $props();
</script>

<div>
  <p>
    <span>{title}</span>
    {#if subtitle}<small class="selectable">{subtitle}</small>{/if}
  </p>
  {@render children?.()}
</div>

<style>
  div {
    display: flex;
    min-height: 40px;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px 28px;
    padding: 11px 14px;
  }

  p {
    min-width: 0;
    flex: 1 1 190px;
    font-size: 13.5px;
  }

  small {
    display: block;
    padding-top: 3px;
    color: var(--secondary);
    font-size: 12px;
    overflow-wrap: anywhere;
  }
</style>
