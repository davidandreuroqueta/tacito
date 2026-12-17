<script lang="ts">
  import { TriangleAlert, X } from "lucide";
  import { t } from "../lib/l10n";
  import Icon from "./Icon.svelte";
  import IconButton from "./IconButton.svelte";

  let { text, dismiss }: { text: string; dismiss: () => void } = $props();
</script>

<div role="alert">
  <span class="sign"><Icon icon={TriangleAlert} size={15} weight={2.2} /></span>
  <p class="selectable">{text}</p>
  <span class="close"><IconButton icon={X} help={t("Dismiss the notice")} act={dismiss} /></span>
</div>

<style>
  div {
    display: flex;
    align-items: flex-start;
    gap: 10px;
    padding: 9px 4px 9px 12px;
    border: 1px solid var(--warning-stroke);
    border-radius: 12px;
    background: var(--warning-fill);
    font-size: 12.5px;
  }

  .sign {
    padding-top: 1px;
    color: var(--warning);
  }

  p {
    display: -webkit-box;
    flex: 1;
    overflow: hidden;
    overflow-wrap: anywhere;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 4;
    line-clamp: 4;
  }

  .close {
    height: 18px;
    margin-top: -5px;
  }
</style>
