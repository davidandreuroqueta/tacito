<script lang="ts">
  import { lines } from "../lib/markdown";

  type Properties = { markdown: string; size?: number; color?: string };
  let { markdown, size = 13.5, color = "var(--ink)" }: Properties = $props();
</script>

<div class="selectable" style:font-size="{size}px" style:color>
  {#each lines(markdown) as line, index (index)}
    {#if line.kind === "group"}
      <h3 class="label">{line.text}</h3>
    {:else if line.kind === "bullet"}
      <p class="bullet" style:margin-left="{line.level * 14 + 2}px">{line.text}</p>
    {:else}
      <p>{line.text}</p>
    {/if}
  {/each}
</div>

<style>
  div {
    line-height: 1.34;
    overflow-wrap: anywhere;
  }

  h3 {
    padding: 10px 0 3px;
  }

  h3:first-child {
    padding-top: 2px;
  }

  p {
    padding: 2.25px 0;
  }

  .bullet {
    position: relative;
    padding-left: 12px;
  }

  .bullet::before {
    position: absolute;
    top: calc(2.25px + 0.65em - 2px);
    left: 0;
    width: 4px;
    height: 4px;
    border-radius: 2px;
    background: currentcolor;
    content: "";
    opacity: 0.55;
  }
</style>
