<script lang="ts">
  let { color, size = 7, hollow = false }: { color: string; size?: number; hollow?: boolean } = $props();
</script>

<i class:hollow style:--color={color} style:--size="{size}px" aria-hidden="true"></i>

<style>
  i {
    display: inline-block;
    width: var(--size);
    height: var(--size);
    flex: none;
    border-radius: 50%;
    background: var(--color);
  }

  .hollow {
    border: 1px solid var(--color);
    background: none;
  }
</style>
