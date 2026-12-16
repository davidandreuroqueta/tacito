<script lang="ts">
  import { initials, speakerColor } from "../lib/people";

  let { names, size = 20 }: { names: string[]; size?: number } = $props();
</script>

<span class="stack" aria-hidden="true" style:--size="{size}px">
  {#each names.slice(0, 3) as name, index (name)}
    <i style:background="var(--speaker-{speakerColor(name)})" style:z-index={3 - index}>{initials(name)}</i>
  {/each}
</span>

<style>
  .stack {
    display: inline-flex;
    flex: none;
  }

  i {
    position: relative;
    display: inline-flex;
    width: var(--size);
    height: var(--size);
    align-items: center;
    justify-content: center;
    border: 1.5px solid var(--card);
    border-radius: 50%;
    color: #ffffff;
    font-size: calc(var(--size) * 0.42);
    font-style: normal;
    font-weight: 600;
  }

  i + i {
    margin-left: calc(var(--size) * -0.3);
  }
</style>
