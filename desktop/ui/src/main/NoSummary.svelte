<script lang="ts">
  import { Sparkles } from "lucide";
  import { t } from "../lib/l10n";
  import EmptyState from "../parts/EmptyState.svelte";

  let { transcribed }: { transcribed: boolean } = $props();
</script>

<div>
  <EmptyState
    icon={Sparkles}
    title={t("No summary yet")}
    text={transcribed
      ? t("The summary is made after the transcript. Ask Tácito on the right in the meantime.")
      : t("I will write it when the meeting is transcribed.")}
  />
</div>

<style>
  div {
    padding-top: 24px;
  }
</style>
