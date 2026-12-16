import type { Fields } from "../lib/read";

export type Scene = {
  name: string;
  window: string;
  width: number;
  height: number;
  state: Fields;
  answers: Record<string, unknown>;
  opened?: Fields;
  ready?: () => boolean;
  adjust?: () => void;
};
