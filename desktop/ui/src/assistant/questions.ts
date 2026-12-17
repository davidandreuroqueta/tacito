import { t } from "../lib/l10n";

export function general(): string[] {
  return [
    t("What did we agree in my last meeting?"),
    t("Which tasks are still open?"),
    t("What happened this week?"),
  ];
}

export function aboutOne(): string[] {
  return [t("What did we decide?"), t("What did I promise to do?"), t("Draft a short follow-up email")];
}
