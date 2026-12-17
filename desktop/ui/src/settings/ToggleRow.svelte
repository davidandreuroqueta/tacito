<script lang="ts">
  import Row from "./Row.svelte";
  import Switch from "./Switch.svelte";

  type Properties = {
    title: string;
    subtitle?: string;
    on: boolean;
    disabled?: boolean;
    set: (on: boolean) => void;
  };
  let { title, subtitle, on, disabled = false, set }: Properties = $props();
</script>

<Row {title} {subtitle}><Switch {on} text={title} {disabled} {set} /></Row>
