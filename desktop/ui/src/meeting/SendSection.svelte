<script lang="ts">
  import { type MeetingSend, type SendAction, meetingKey } from "../lib/actions";
  import { t } from "../lib/l10n";
  import Bars from "../parts/Bars.svelte";
  import LinkText from "../parts/LinkText.svelte";
  import SectionTitle from "../parts/SectionTitle.svelte";
  import type { MeetingPanel } from "./panel.svelte";
  import ProjectRow from "./ProjectRow.svelte";

  let { panel }: { panel: MeetingPanel } = $props();

  function status(action: SendAction, send: MeetingSend | undefined): string {
    if (panel.isBusy(meetingKey(action))) return t("Sending to %@…", action.label);
    switch (send?.state) {
      case "pending":
        return t("It will go to %@ when processing ends", action.label);
      case "sent":
        return t("Sent to %@", action.label);
      case "error":
        return t("Could not send to %@: %@", action.label, send.error ?? "");
      default:
        return t("Not sent to %@", action.label);
    }
  }

  function button(send: MeetingSend | undefined): string | undefined {
    switch (send?.state) {
      case "pending":
        return undefined;
      case "sent":
        return t("Send again");
      case "error":
        return t("Retry");
      default:
        return t("Send");
    }
  }
</script>

{#if panel.project}
  <section>
    <SectionTitle title={t("Project")} />
    <div class="project"><ProjectRow picker={panel.project} /></div>
  </section>
{/if}
{#if panel.meetingActions.length > 0}
  <section>
    <SectionTitle title={t("Share")} />
    {#each panel.meetingActions as action (meetingKey(action))}
      {@const send = panel.sends[action.plugin]}
      {@const label = button(send)}
      <div class="row">
        <div>
          <p class:failed={send?.state === "error"}>{status(action, send)}</p>
          {#if send?.state === "sent" && send.detail}
            <p class="detail ellipsis" title={send.detail}>{send.detail}</p>
          {/if}
        </div>
        {#if panel.isBusy(meetingKey(action))}
          <Bars height={11} width={2} />
        {:else if label}
          <LinkText text={label} act={() => void panel.sendMeeting(action)} />
        {/if}
      </div>
    {/each}
  </section>
{/if}

<style>
  .project {
    max-width: 320px;
  }

  .row {
    display: flex;
    align-items: baseline;
    gap: 18px;
    font-size: 13px;
  }

  .row + .row {
    padding-top: 8px;
  }

  .row div {
    flex: 1;
    min-width: 0;
  }

  .failed {
    color: var(--error);
  }

  .detail {
    padding-top: 2px;
    color: var(--secondary);
    font-size: 11.5px;
  }
</style>
