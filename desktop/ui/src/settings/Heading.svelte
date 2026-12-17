<script lang="ts">
  let { title, subtitle }: { title: string; subtitle?: string } = $props();
</script>

<header>
  <h1>{title}</h1>
  {#if subtitle}<p>{subtitle}</p>{/if}
</header>

<style>
  h1 {
    font-size: 24px;
    font-weight: 550;
    letter-spacing: -0.042em;
  }

  p {
    padding-top: 6px;
    color: var(--secondary);
    font-size: 13.5px;
  }
</style>
