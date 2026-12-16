<script lang="ts">
  import type { Snippet } from "svelte";

  type Properties = { title?: string; footer?: string | undefined; children: Snippet };
  let { title, footer, children }: Properties = $props();
</script>

<section>
  {#if title}<h2>{title}</h2>{/if}
  <div>{@render children()}</div>
  {#if footer}<p>{footer}</p>{/if}
</section>

<style>
  section {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }

  h2 {
    padding-left: 4px;
    color: var(--secondary);
    font-size: 13px;
    font-weight: 550;
  }

  div {
    border: 1px solid var(--hairline);
    border-radius: 12px;
    background: var(--card);
  }

  div > :global(* + *)::before {
    position: absolute;
    top: 0;
    right: 0;
    left: var(--inset, 14px);
    border-top: 1px solid var(--hairline);
    content: "";
  }

  div > :global(*) {
    position: relative;
  }

  p {
    padding: 0 4px;
    color: var(--secondary);
    font-size: 12px;
  }
</style>
