<script lang="ts">
  type Properties = { color?: string; height?: number; width?: number; still?: boolean };
  const BEAT_MS = 450;
  const WAVES = [
    [0.7, 0.75, 1.15],
    [1.1, 1.05, 0.7],
    [0.85, 0.65, 1.2],
    [1.2, 0.9, 0.9],
  ];
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  let { color = "var(--pink)", height = 14, width = 3, still = false }: Properties = $props();
  let beat = $state(0);
  const wave = $derived(still || calm ? [1, 1, 1] : (WAVES[beat % WAVES.length] ?? []));

  $effect(() => {
    if (still || calm) return;
    const timer = setInterval(() => (beat += document.hidden ? 0 : 1), BEAT_MS);
    return () => clearInterval(timer);
  });
</script>

<span
  class="bars"
  aria-hidden="true"
  style:--bar={color}
  style:--height="{height}px"
  style:--width="{width}px"
>
  {#each wave as size, index (index)}<i style:scale="1 {size}"></i>{/each}
</span>

<style>
  .bars {
    display: inline-flex;
    flex: none;
    align-items: center;
    gap: calc(var(--width) * 0.85);
    height: var(--height);
  }

  i {
    width: var(--width);
    border-radius: var(--width);
    background: var(--bar);
  }

  i:nth-child(1) {
    height: 57%;
  }

  i:nth-child(2) {
    height: 100%;
  }

  i:nth-child(3) {
    height: 36%;
  }
</style>
