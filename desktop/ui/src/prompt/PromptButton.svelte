<script lang="ts">
  type Properties = { text: string; preferred?: boolean; act: () => void };
  let { text, preferred = false, act }: Properties = $props();
</script>

<button class:preferred onclick={act}>{text}</button>

<style>
  button {
    height: 26px;
    padding: 0 13px;
    border-radius: 13px;
    background: rgb(var(--shade) / 9%);
    font-size: 13px;
    font-weight: 550;
  }

  .preferred {
    background: var(--pink-fill);
    color: #ffffff;
  }

  button:hover {
    filter: brightness(0.96);
  }
</style>
