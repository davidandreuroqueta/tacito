import { prefersReducedMotion } from "svelte/motion";

export function lasting(milliseconds: number): number {
  return prefersReducedMotion.current ? 0 : milliseconds;
}

export function smooth(): ScrollBehavior {
  return prefersReducedMotion.current ? "auto" : "smooth";
}
