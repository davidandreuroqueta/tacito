import { t } from "./l10n";

export function templateTitle(template: string): string {
  switch (template) {
    case "client":
      return t("Client");
    case "internal":
      return t("Internal");
    case "one-on-one":
      return "1:1";
    case "committee":
      return t("Committee");
    default:
      return template;
  }
}
