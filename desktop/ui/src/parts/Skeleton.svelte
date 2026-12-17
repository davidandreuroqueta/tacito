<script lang="ts">
  let { widths }: { widths: number[] } = $props();
</script>

{#each widths as width (width)}
  <span style:width="{width}%"></span>
{/each}

<style>
  span {
    display: block;
    height: 10px;
    margin-top: 9px;
    border-radius: 5px;
    background: var(--muted);
  }
</style>
