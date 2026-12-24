"use client";

import { animate, motionValue } from "motion/react";

// The demo's pointer. Scenes move it over the real parts of the page and it "clicks" them, so a scene
// shows exactly what a visitor's own click would do.

export const pointer = {
  x: motionValue(0),
  y: motionValue(0),
  shown: motionValue(0),
  pressed: motionValue(1),
};

export class Stopped extends Error {}

export function wait(ms: number, signal: AbortSignal): Promise<void> {
  return new Promise((resolve, reject) => {
    if (signal.aborted) return reject(new Stopped());
    const timer = setTimeout(done, ms);
    function done() {
      signal.removeEventListener("abort", stop);
      resolve();
    }
    function stop() {
      clearTimeout(timer);
      reject(new Stopped());
    }
    signal.addEventListener("abort", stop, { once: true });
  });
}

export function showPointer(x: number, y: number) {
  pointer.x.jump(x);
  pointer.y.jump(y);
  animate(pointer.shown, 1, { duration: 0.25 });
}

export function hidePointer() {
  animate(pointer.shown, 0, { duration: 0.25 });
}

/** Moves the way a hand does: quick off the mark, slowing into the target, on a slight arc. */
export async function movePointer(x: number, y: number, signal: AbortSignal, seconds?: number): Promise<void> {
  const fromX = pointer.x.get();
  const fromY = pointer.y.get();
  const distance = Math.hypot(x - fromX, y - fromY);
  const duration = seconds ?? Math.min(1.25, 0.42 + distance / 1100);
  const bend = Math.min(46, distance * 0.09);
  const nx = distance ? -(y - fromY) / distance : 0;
  const ny = distance ? (x - fromX) / distance : 0;
  const run = animate(0, 1, {
    duration,
    ease: [0.45, 0.05, 0.15, 1],
    onUpdate: (t) => {
      const arc = Math.sin(t * Math.PI) * bend;
      pointer.x.set(fromX + (x - fromX) * t + nx * arc);
      pointer.y.set(fromY + (y - fromY) * t + ny * arc);
    },
  });
  try {
    await wait(duration * 1000, signal);
  } catch (error) {
    run.stop();
    throw error;
  }
}

export function centerOf(target: Element | string): { x: number; y: number } | null {
  const element = typeof target === "string" ? document.querySelector(target) : target;
  if (!element) return null;
  const box = element.getBoundingClientRect();
  if (box.width === 0) return null;
  return { x: box.left + box.width / 2, y: box.top + box.height / 2 };
}

/** Goes to an element. False when it isn't on the page right now. */
export async function movePointerTo(target: Element | string, signal: AbortSignal, seconds?: number): Promise<boolean> {
  const spot = centerOf(target);
  if (!spot) return false;
  await movePointer(spot.x, spot.y, signal, seconds);
  return true;
}

export async function press(signal: AbortSignal): Promise<void> {
  animate(pointer.pressed, 0.84, { duration: 0.08 });
  await wait(110, signal);
  animate(pointer.pressed, 1, { duration: 0.16 });
}
