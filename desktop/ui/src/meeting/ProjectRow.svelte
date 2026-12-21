<script lang="ts">
  import { on } from "../lib/bridge";
  import { t } from "../lib/l10n";
  import { projectNames, projectStatus, selectedProject } from "../lib/projects";
  import type { Fields } from "../lib/read";
  import LinkText from "../parts/LinkText.svelte";
  import Select from "../parts/Select.svelte";
  import type { ProjectPicker } from "./project.svelte";

  let { picker }: { picker: ProjectPicker } = $props();
  const names = $derived(projectNames(picker.shown));
  const status = $derived(picker.error || projectStatus(picker.shown));
  let name = $state("");

  $effect(() => on("project", (told: Fields) => picker.hear(told)));

  function choose(index: number): void {
    if (index <= names.length) {
      void picker.choose(names[index]);
      return;
    }
    name = "";
    picker.naming = true;
  }

  function cancel(): void {
    picker.naming = false;
  }

  function keys(event: KeyboardEvent): void {
    if (event.key === "Enter") void picker.create(name);
    if (event.key !== "Escape") return;
    event.stopPropagation();
    cancel();
  }
</script>

{#if picker.naming}
  <div class="naming">
    <input
      bind:value={name}
      placeholder={t("Project name")}
      aria-label={t("Project name")}
      title={t("The name the meetings of this project will carry.")}
      onkeydown={keys}
      {@attach (field) => field.focus()}
    />
    <LinkText text={t("Create")} disabled={!name.trim()} act={() => void picker.create(name)} />
    <LinkText text={t("Cancel")} act={cancel} />
  </div>
{:else}
  <Select
    title={t("Project")}
    choices={[...names, t("No project"), t("New project…")]}
    selected={selectedProject(picker.shown)}
    placeholder={t("Choose a project")}
    {choose}
  />
{/if}
{#if status}<p class:failed={picker.error} role="status">{status}</p>{/if}

<style>
  .naming {
    display: flex;
    align-items: center;
    gap: 10px;
  }

  input {
    flex: 1;
    height: 24px;
    padding: 0 9px;
    border-radius: 7px;
    background: rgb(var(--shade) / 8%);
    font-size: 11.5px;
  }

  p {
    padding-top: 4px;
    color: var(--secondary);
    font-size: 11px;
    overflow-wrap: anywhere;
  }

  .failed {
    color: var(--error);
  }
</style>
