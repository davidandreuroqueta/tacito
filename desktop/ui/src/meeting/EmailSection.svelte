<script lang="ts">
  import { Check, Copy, Mail } from "lucide";
  import { t } from "../lib/l10n";
  import BrandButton from "../parts/BrandButton.svelte";
  import Problem from "../parts/Problem.svelte";
  import SectionTitle from "../parts/SectionTitle.svelte";
  import type { MeetingPanel } from "./panel.svelte";

  let { panel }: { panel: MeetingPanel } = $props();
  const writing = $derived(panel.isBusy("email"));
  const write = () => void panel.writeEmail();

  function fit(area: HTMLTextAreaElement): void {
    area.style.height = "0";
    area.style.height = `${Math.max(area.scrollHeight, 220)}px`;
  }

  let area = $state<HTMLTextAreaElement>();
  $effect(() => {
    if (area && panel.email?.body === area.value) fit(area);
  });
</script>

<section>
  <SectionTitle title={t("Follow-up email")} meta={panel.email ? t("draft") : undefined} />
  {#if panel.email}
    <div class="editor">
      <p>
        <span>{t("To")}</span>
        <b class="selectable">
          {panel.email.to.length > 0
            ? panel.email.to.join(", ")
            : t("no addresses: add them in your mail program")}
        </b>
      </p>
      <label>
        <span>{t("Subject")}</span>
        <input type="text" bind:value={panel.email.subject} />
      </label>
      <textarea bind:this={area} bind:value={panel.email.body} aria-label={t("Email text")}></textarea>
    </div>
    <div class="buttons">
      <BrandButton text={t("Open in your mail")} icon={Mail} act={() => panel.openEmail()} />
      <BrandButton
        text={panel.clipboard.copied ? t("Copied") : t("Copy")}
        icon={panel.clipboard.copied ? Check : Copy}
        look="secondary"
        act={() => panel.copyEmail()}
      />
      <BrandButton text={t("Regenerate")} look="plain" busy={writing} act={write} />
    </div>
    {#if panel.clipboard.error}<div class="problem"><Problem text={panel.clipboard.error} /></div>{/if}
    <p class="note">
      {t("Written in your voice from the summary. Nothing is sent until you send it from your mail.")}
    </p>
  {:else}
    <BrandButton
      text={writing ? t("Writing in your voice…") : t("Write draft")}
      icon={Mail}
      busy={writing}
      act={write}
    />
    <p class="note">{t("The AI writes it in your voice from the summary. Nothing is sent.")}</p>
  {/if}
</section>

<style>
  .editor {
    display: flex;
    flex-direction: column;
    gap: 6px;
    padding: 12px;
    border: 1px solid var(--border);
    border-radius: 18px;
    background: var(--card);
  }

  .editor p,
  label {
    display: flex;
    align-items: baseline;
    gap: 10px;
    font-size: 12.5px;
  }

  .editor span {
    width: 46px;
    flex: none;
    color: var(--secondary);
  }

  b,
  input {
    flex: 1;
    font-weight: 550;
    overflow-wrap: anywhere;
  }

  textarea {
    overflow: hidden;
    padding: 7px 5px 0;
    border-top: 1px solid var(--border);
    margin-top: 4px;
    font-size: 13.5px;
    resize: none;
  }

  .buttons {
    display: flex;
    flex-wrap: wrap;
    gap: 7px;
    padding-top: 10px;
  }

  .problem {
    padding-top: 8px;
  }

  .note {
    padding-top: 8px;
    color: var(--secondary);
    font-size: 12px;
  }
</style>
