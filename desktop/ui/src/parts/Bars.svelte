<script lang="ts">
  type Properties = { color?: string; height?: number; width?: number; still?: boolean };
  let { color = "var(--pink)", height = 14, width = 3, still = false }: Properties = $props();
</script>

<span
  class="bars"
  class:still
  aria-hidden="true"
  style:--bar={color}
  style:--height="{height}px"
  style:--width="{width}px"
>
  <i></i><i></i><i></i>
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
    animation: wave 1.15s ease-in-out infinite;
    background: var(--bar);
  }

  i:nth-child(1) {
    height: 57%;
    animation-delay: -0.2s;
  }

  i:nth-child(2) {
    height: 100%;
    animation-delay: -0.55s;
  }

  i:nth-child(3) {
    height: 36%;
    animation-delay: -0.9s;
  }

  .still i {
    animation: none;
  }

  @keyframes wave {
    0%,
    100% {
      transform: scaleY(0.6);
    }

    50% {
      transform: scaleY(1.2);
    }
  }

  @media (prefers-reduced-motion: reduce) {
    i {
      animation: none;
    }
  }
</style>
