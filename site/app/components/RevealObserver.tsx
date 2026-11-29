"use client";

import { useEffect } from "react";

// Adds `in` to every `.reveal` element as it scrolls into view.
// Elements stay visible if JavaScript never runs, because the hidden
// state only applies once this component has marked <html>.
export default function RevealObserver() {
  useEffect(() => {
    const els = Array.from(document.querySelectorAll<HTMLElement>(".reveal"));
    if (!("IntersectionObserver" in window)) {
      els.forEach((el) => el.classList.add("in"));
      return;
    }
    const io = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) {
            entry.target.classList.add("in");
            io.unobserve(entry.target);
          }
        }
      },
      { rootMargin: "0px 0px -8% 0px", threshold: 0.12 },
    );
    // Anything already on screen shows at once, without a fade.
    const vh = window.innerHeight;
    els.forEach((el) => {
      const r = el.getBoundingClientRect();
      if (r.top < vh && r.bottom > 0) el.classList.add("in");
      else io.observe(el);
    });
    document.documentElement.classList.add("reveal-on");
    return () => io.disconnect();
  }, []);

  return null;
}
