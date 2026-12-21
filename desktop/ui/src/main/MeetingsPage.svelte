<script lang="ts">
  import { Folder } from "lucide";
  import { tell } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { type Meeting, byDay, dayTitle } from "../lib/meetings";
  import Bars from "../parts/Bars.svelte";
  import Page from "../parts/Page.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Problem from "../parts/Problem.svelte";
  import SectionHeading from "../parts/SectionHeading.svelte";
  import MeetingRow from "./MeetingRow.svelte";
  import { sectionTitle } from "./sections";
  import { workspace } from "./workspace.svelte";

  const groups = $derived(byDay(workspace.recent));
  const now = new Date();

  function found(results: Meeting[]): string {
    if (results.length === 0) return t("No results for “%@”", workspace.searched);
    return t("%lld results", results.length);
  }
</script>

<Page title={sectionTitle("meetings")} gap={24}>
  {#snippet actions()}
    <PillButton size="medium" text={t("Open folder")} icon={Folder} act={() => tell("open.meetings")} />
  {/snippet}
  {#if workspace.searching}
    <p class="searching"><Bars color="var(--secondary)" height={11} width={2} /> {t("Searching…")}</p>
  {/if}
  {#if workspace.results}
    <section>
      <div class="found">
        {#if workspace.searchError}
          <Problem text={workspace.searchError} />
        {:else}
          <SectionHeading title={found(workspace.results)} trailing="“{workspace.searched}”" />
        {/if}
        <button onclick={() => workspace.clearSearch()}>{t("Clear")}</button>
      </div>
      {#each workspace.results as meeting (meeting.folder)}<MeetingRow {meeting} dated />{/each}
    </section>
  {:else}
    {#each groups as group (group.day)}
      <section>
        <SectionHeading title={dayTitle(group.day, now)} trailing={String(group.meetings.length)} />
        {#each group.meetings as meeting (meeting.folder)}<MeetingRow {meeting} />{/each}
      </section>
    {:else}
      <p class="none">{t("No meetings yet. I will ask you when the first one starts.")}</p>
    {/each}
  {/if}
</Page>

<style>
  section {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }

  .searching {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--secondary);
    font-size: 13px;
  }

  .found {
    display: flex;
    align-items: baseline;
    gap: 12px;
  }

  .found button {
    font-size: 12.5px;
    font-weight: 550;
  }

  .none {
    color: var(--secondary);
  }
</style>
