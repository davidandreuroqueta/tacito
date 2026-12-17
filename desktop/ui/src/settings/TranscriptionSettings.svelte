<script lang="ts">
  import { BookA, Circle } from "lucide";
  import { t } from "../lib/l10n";
  import { engineDetail, engineName } from "../lib/settings";
  import { sectionTitle } from "../main/sections";
  import { workspace } from "../main/workspace.svelte";
  import { DONE } from "../parts/shapes";
  import Icon from "../parts/Icon.svelte";
  import PillButton from "../parts/PillButton.svelte";
  import Group from "./Group.svelte";
  import Heading from "./Heading.svelte";
  import Row from "./Row.svelte";
  import { pageTitle, settings } from "./settings.svelte";
  import ToggleRow from "./ToggleRow.svelte";

  const values = $derived(settings.values);
</script>

<Heading
  title={pageTitle("transcription")}
  subtitle={t("Transcription runs on this computer unless you choose ElevenLabs.")}
/>
<Group title={t("Engine")} footer={t("The engine is used for the next meetings you record.")}>
  {#each values?.engines ?? [] as engine (engine)}
    {@const chosen = values?.engine === engine}
    <button
      aria-pressed={chosen}
      disabled={settings.saving.has("engine")}
      onclick={() => !chosen && void settings.set("engine", engine)}
    >
      <Row title={engineName(engine)} subtitle={engineDetail(engine)}>
        <span class:chosen><Icon icon={chosen ? DONE : Circle} size={18} /></span>
      </Row>
    </button>
  {/each}
</Group>
<Group title={t("Speakers")}>
  <ToggleRow
    title={t("Tell voices apart")}
    subtitle={t("Separates who speaks with pyannote, on this computer")}
    on={values?.voices ?? true}
    set={(on) => void settings.set("voices.enabled", on)}
  />
  <Row
    title={sectionTitle("dictionary")}
    subtitle={t("Names and terms the transcription must spell correctly")}
  >
    <PillButton text={t("Open")} icon={BookA} act={() => workspace.go("dictionary")} />
  </Row>
</Group>

<style>
  button {
    display: block;
    width: 100%;
    text-align: left;
  }

  span {
    color: color-mix(in srgb, var(--secondary) 50%, transparent);
  }

  .chosen {
    color: var(--ink);
  }
</style>
