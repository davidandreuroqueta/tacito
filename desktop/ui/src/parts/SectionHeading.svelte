<script lang="ts">
  let { title, trailing }: { title: string; trailing?: string } = $props();
</script>

<header>
  <h2>{title}</h2>
  {#if trailing}<span>{trailing}</span>{/if}
</header>

<style>
  header {
    display: flex;
    flex: 1;
    align-items: baseline;
    justify-content: space-between;
    gap: 12px;
    padding-bottom: 2px;
    color: var(--secondary);
  }

  h2 {
    font-size: 13px;
    font-weight: 550;
  }

  span {
    font-size: 12px;
  }
</style>
