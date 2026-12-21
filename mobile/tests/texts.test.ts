import en from "@/i18n/en.json";
import es from "@/i18n/es.json";
import { dayTitle, duration, greeting, t } from "@/i18n/texts";
import sampleEn from "@/samples/en.json";
import sampleEs from "@/samples/es.json";

const placeholders = (text: string): string[] => (text.match(/\{\w+\}/g) ?? []).sort();

describe("texts", () => {
  it("say the same in both languages", () => {
    expect(Object.keys(es)).toEqual(Object.keys(en));
    for (const [key, text] of Object.entries(en)) {
      expect([key, placeholders(es[key as keyof typeof en])]).toEqual([key, placeholders(text)]);
    }
    expect(sampleEs.said.map(([at]) => at)).toEqual(sampleEn.said.map(([at]) => at));
  });

  it("greets by the hour and by the first name", () => {
    expect(greeting("Sam Taylor", new Date(2026, 0, 1, 9))).toBe("Good morning, Sam");
    expect(greeting("", new Date(2026, 0, 1, 15))).toBe("Good afternoon");
    expect(greeting("", new Date(2026, 0, 1, 23))).toBe("Good evening");
  });

  it("names the days close to today", () => {
    const now = new Date(2026, 11, 16, 12);
    expect(dayTitle("2026-12-16T09:00:00", now)).toBe("Today");
    expect(dayTitle("2026-12-15T09:00:00", now)).toBe("Yesterday");
    expect(dayTitle("2026-12-03T09:00:00", now)).toContain("3 December");
  });

  it("shows short and long durations", () => {
    expect([duration(42), duration(2520)]).toEqual(["42 s", "42 min"]);
    expect(t("transcribedTo", { done: "1:00", total: "2:00" })).toBe("1:00 of 2:00");
  });
});
