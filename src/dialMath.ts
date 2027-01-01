import type { Rule } from "./types";

/** Degrees from the top, clockwise. Ticks stand 1.5 degrees apart. */
export const TICK = 1.5;
/** Up to this many stations stay where they are; with more the dial turns. */
export const FIXED = 9;
/** The ring around the cover is open at the bottom. */
export const RING = 150;

/** The order in which rules are tried: pausing first, then by priority. */
export function byOrder(a: Rule, b: Rule): number {
  return (
    Number(b.action.kind === "pause") - Number(a.action.kind === "pause") ||
    b.priority - a.priority ||
    a.id.localeCompare(b.id)
  );
}
export interface Station {
  index: number;
  angle: number;
  /** Stations between this one and the top of a turning dial; 0 on a fixed one. */
  away: number;
}
/** Where the visible stations stand. `focus` is the one a turning dial holds at the top. */
export function stations(count: number, focus: number): Station[] {
  // Rounded away from the top on both sides, so the dial stays symmetric.
  const grid = (angle: number) =>
    Math.sign(angle) * Math.round(Math.abs(angle) / TICK) * TICK || 0;
  if (count <= FIXED) {
    const step = count > 1 ? Math.min(25.5, 156 / (count - 1)) : 0;
    return Array.from({ length: count }, (_, index) => ({
      index,
      angle: grid((index - (count - 1) / 2) * step),
      away: 0,
    }));
  }
  return [-4, -3, -2, -1, 0, 1, 2, 3, 4].map((away) => ({
    index: (((focus + away) % count) + count) % count,
    angle: away * 21,
    away: Math.abs(away),
  }));
}
/** Degrees from the top, clockwise, of a point measured from the centre of the cover. */
export function angleOf(x: number, y: number): number {
  return (Math.atan2(x, -y) * 180) / Math.PI;
}
/** The shorter way from one angle to another, from -180 to 180. */
export function between(from: number, to: number): number {
  return ((((to - from + 180) % 360) + 360) % 360) - 180;
}
/**
 * Follows a pointer around the ring. The angle keeps counting past the ends, so a drag
 * that leaves the ring at its end stays there instead of appearing at its start.
 */
export function follow(previous: number, angle: number): number {
  const by = between(previous, angle);
  // Straight across the cover there is no way round to follow.
  return Math.abs(by) > 90 ? angle : previous + by;
}
/** How far along the ring an angle lies, from 0 to 1. */
export function ringValue(angle: number): number {
  return Math.min(1, Math.max(0, (angle + RING) / (2 * RING)));
}
export function onCircle(radius: number, angle: number): [number, number] {
  const a = (angle * Math.PI) / 180;
  return [radius * Math.sin(a), -radius * Math.cos(a)];
}
