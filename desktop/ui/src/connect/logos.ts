const files = import.meta.glob<string>("../../../../Sources/TacitoCore/Resources/Logos/*.svg", {
  eager: true,
  query: "?url",
  import: "default",
});
const logos = Object.fromEntries(
  Object.entries(files).map(([path, url]) => [path.split("/").at(-1)?.replace(".svg", "") ?? "", url]),
);

export function logo(id: string): string | undefined {
  return logos[id];
}
