import { t } from "@/i18n/texts";
import en from "@/samples/en.json";
import es from "@/samples/es.json";

type Line = [number, string];

type Words = {
  internal: string;
  titles: [string, string, string, string];
  sentAs: string;
  notes: Line[];
  said: Line[];
};

export const SAMPLE_WORDS = (t("record") === "Record" ? en : es) as Words;
