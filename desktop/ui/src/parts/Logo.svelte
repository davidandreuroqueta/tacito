<script lang="ts">
  import icon from "../../../../Resources/brand/tacito-app-icon.svg";

  let { size }: { size: number } = $props();
</script>

<img src={icon} alt="" width={size} height={size} />

<style>
  img {
    display: block;
    flex: none;
  }
</style>
