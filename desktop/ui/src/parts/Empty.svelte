<script lang="ts">
  import Bars from "./Bars.svelte";

  let { title, text }: { title: string; text: string } = $props();
</script>

<div>
  <Bars color="color-mix(in srgb, var(--secondary) 50%, transparent)" height={26} width={6} still />
  <h2>{title}</h2>
  <p>{text}</p>
</div>

<style>
  div {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    padding-top: 40px;
    text-align: center;
  }

  h2 {
    padding-top: 8px;
    font-size: 15px;
    font-weight: 650;
  }

  p {
    max-width: 250px;
    color: var(--secondary);
    font-size: 13px;
  }
</style>
