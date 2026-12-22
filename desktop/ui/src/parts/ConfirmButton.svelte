<script lang="ts">
  import type { IconNode } from "lucide";
  import PillButton from "./PillButton.svelte";

  type Properties = {
    text: string;
    question: string;
    icon?: IconNode;
    busy?: boolean;
    act: () => void;
  };
  let { text, question, icon, busy = false, act }: Properties = $props();
  let sure = $state(false);

  function press(): void {
    if (sure) act();
    sure = !sure;
  }
</script>

<span onfocusout={() => (sure = false)}>
  <PillButton text={sure ? question : text} look={sure ? "filled" : "outline"} {icon} {busy} act={press} />
</span>

<style>
  span {
    display: contents;
  }
</style>
