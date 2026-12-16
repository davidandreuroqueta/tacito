<script lang="ts">
  let { size = 14 }: { size?: number } = $props();
</script>

<span style:width="{size}px" style:height="{size}px" aria-hidden="true"></span>

<style>
  span {
    display: inline-block;
    flex: none;
    animation: turn 0.9s steps(12) infinite;
    border: 1.6px solid color-mix(in srgb, currentcolor 25%, transparent);
    border-top-color: currentcolor;
    border-radius: 50%;
  }

  @keyframes turn {
    to {
      transform: rotate(1turn);
    }
  }
</style>
