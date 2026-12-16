<script lang="ts">
  import type { Snippet } from "svelte";

  type Properties = {
    title?: string;
    subtitle?: string;
    gap?: number;
    actions?: Snippet;
    children: Snippet;
  };
  let { title, subtitle, gap = 18, actions, children }: Properties = $props();
</script>

<div class="scroll">
  <div class="page" style:gap="{gap}px">
    {#if title}
      <header>
        <div>
          <h1>{title}</h1>
          {@render actions?.()}
        </div>
        {#if subtitle}<p>{subtitle}</p>{/if}
      </header>
    {/if}
    {@render children()}
  </div>
</div>

<style>
  .scroll {
    height: 100%;
    overflow-y: auto;
  }

  .page {
    display: flex;
    max-width: 900px;
    flex-direction: column;
    margin: 0 auto;
    padding: 34px 40px 40px;
  }

  header div {
    display: flex;
    align-items: center;
    justify-content: space-between;
  }

  h1 {
    font-size: 26px;
    font-weight: 500;
    letter-spacing: -0.02em;
  }

  p {
    padding-top: 5px;
    color: var(--secondary);
    font-size: 13.5px;
  }
</style>
