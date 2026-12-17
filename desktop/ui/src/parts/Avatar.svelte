<script lang="ts">
  import { initials } from "../lib/people";

  let { name, large = false }: { name: string; large?: boolean } = $props();
</script>

<span class:large aria-hidden="true">{initials(name)}</span>

<style>
  span {
    display: inline-flex;
    width: 28px;
    height: 28px;
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 50%;
    background: var(--avatar);
    font-size: 11px;
    font-weight: 650;
  }

  .large {
    width: 52px;
    height: 52px;
    font-size: 17px;
  }
</style>
