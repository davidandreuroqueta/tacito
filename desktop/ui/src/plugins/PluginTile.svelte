<script lang="ts">
  import type { Display } from "../lib/plugins";
  import Icon from "../parts/Icon.svelte";
  import { symbolIcon } from "./symbols";

  let { display, size = 44 }: { display: Display; size?: number } = $props();
</script>

<span style:--size="{size}px" style:--tint={display.tint ?? "#6b6b78"} aria-hidden="true">
  <Icon icon={symbolIcon(display.symbol)} size={Math.round(size * 0.52)} />
</span>

<style>
  span {
    display: flex;
    width: var(--size);
    height: var(--size);
    flex: none;
    align-items: center;
    justify-content: center;
    border: 1px solid rgb(0 0 0 / 6%);
    border-radius: calc(var(--size) * 0.24);
    background: linear-gradient(
      to bottom right,
      color-mix(in srgb, var(--tint) 95%, transparent),
      color-mix(in srgb, var(--tint) 75%, transparent)
    );
    color: #ffffff;
  }
</style>
