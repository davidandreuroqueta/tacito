<script lang="ts">
  import { type Plugin, statusColor, statusText } from "../lib/plugins";
  import Dot from "../parts/Dot.svelte";

  let { plugin }: { plugin: Plugin } = $props();
</script>

<span><Dot color={statusColor(plugin)} /> {statusText(plugin)}</span>

<style>
  span {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    color: var(--secondary);
    font-size: 12px;
  }
</style>
