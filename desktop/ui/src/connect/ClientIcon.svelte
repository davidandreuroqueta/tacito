<script lang="ts">
  import { Braces } from "lucide";
  import Icon from "../parts/Icon.svelte";
  import { logo } from "./logos";

  let { id, size }: { id: string; size: number } = $props();
  const source = $derived(logo(id));
</script>

{#if source}
  <img src={source} alt="" style:--size="{size}px" />
{:else}
  <span style:--size="{size}px"><Icon icon={Braces} size={size * 0.72} weight={2.2} /></span>
{/if}

<style>
  img,
  span {
    display: block;
    width: var(--size);
    height: var(--size);
    flex: none;
  }

  img {
    padding: calc(var(--size) * 0.14);
    border-radius: calc(var(--size) * 0.28);
    background: #ffffff;
    object-fit: contain;
  }

  span {
    display: flex;
    align-items: center;
    justify-content: center;
  }
</style>
