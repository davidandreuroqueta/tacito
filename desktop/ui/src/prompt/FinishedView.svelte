<script lang="ts">
  import { closeWindow, tell } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { readProject } from "../lib/projects";
  import { type Fields, rows, text } from "../lib/read";
  import { ProjectPicker } from "../meeting/project.svelte";
  import ProjectRow from "../meeting/ProjectRow.svelte";
  import NoticeFrame from "./NoticeFrame.svelte";
  import PromptButton from "./PromptButton.svelte";

  let { notice }: { notice: Fields } = $props();
  const picker = $derived(new ProjectPicker(text(notice["folder"]) ?? "", readProject(notice["project"])));

  function send(action: unknown): void {
    tell("notice.answer", { id: notice["id"], action });
  }
</script>

<NoticeFrame {notice}>
  <div class="project">
    <h2>{t("Project")}</h2>
    <div><ProjectRow {picker} /></div>
  </div>
  <footer>
    {#each rows(notice["actions"]) as action (action["id"])}
      <PromptButton text={text(action["label"]) ?? ""} act={() => send(action["id"])} />
    {/each}
    <PromptButton text={t("Close")} act={closeWindow} />
  </footer>
</NoticeFrame>

<style>
  .project {
    display: flex;
    gap: 10px;
    padding-top: 10px;
  }

  .project > div {
    min-width: 0;
    flex: 1;
  }

  h2 {
    padding-top: 5px;
    color: var(--secondary);
    font-size: 11.5px;
    font-weight: 550;
  }

  footer {
    display: flex;
    flex-wrap: wrap;
    justify-content: flex-end;
    gap: 6px;
    padding-top: 12px;
  }
</style>
