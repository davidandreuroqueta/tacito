import type { IconNode } from "lucide";

const SOLID = { fill: "currentColor" };
const CUT = { stroke: "var(--cut, var(--card))" };

export const RECORD: IconNode = [
  ["circle", { cx: "12", cy: "12", r: "10" }],
  ["circle", { cx: "12", cy: "12", r: "4.2", stroke: "none", ...SOLID }],
];

export const DONE: IconNode = [
  ["circle", { cx: "12", cy: "12", r: "10", ...SOLID }],
  ["path", { d: "m8 12.4 2.8 2.8L16 9.6", ...CUT }],
];

export const WARNING: IconNode = [
  ["path", { d: "m21.7 18-8-14a2 2 0 0 0-3.4 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.7-3", ...SOLID }],
  ["path", { d: "M12 9v4", ...CUT }],
  ["path", { d: "M12 17h.01", ...CUT }],
];

export const STOP: IconNode = [["rect", { x: "5", y: "5", width: "14", height: "14", rx: "2.5", ...SOLID }]];
