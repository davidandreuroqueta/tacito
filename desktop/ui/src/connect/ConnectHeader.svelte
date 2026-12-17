<script lang="ts">
  import { t } from "../lib/l10n";
  import { workspace } from "../main/workspace.svelte";
  import ConnectButton from "./ConnectButton.svelte";
  import ConnectSheet from "./ConnectSheet.svelte";

  let open = $state(false);
</script>

<div>
  <ConnectButton clients={workspace.clients} act={() => (open = true)} />
  <p>{t("Your AI searches your meetings, reads transcripts and sees open tasks. Read-only.")}</p>
</div>
{#if open}<ConnectSheet clients={workspace.clients} done={() => (open = false)} />{/if}

<style>
  div {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    padding: 4px 0 26px;
  }

  p {
    color: var(--secondary);
    font-size: 11px;
    text-align: center;
  }
</style>
