"use client";

import { useEffect, useState } from "react";
import { Icon } from "./Icon";

export type SectionNavItem = { id: string; label: string; icon: string };

// Floating pill at the bottom of the screen with a link to each section.
// It appears once the hero is scrolled past and highlights the section in view.
export default function SectionNav({ items }: { items: SectionNavItem[] }) {
  const [visible, setVisible] = useState(false);
  const [active, setActive] = useState<string>("");

  useEffect(() => {
    let frame = 0;
    const onScroll = () => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(() => {
        const nearBottom = window.innerHeight + window.scrollY > document.body.scrollHeight - 260;
        setVisible(window.scrollY > window.innerHeight * 0.75 && !nearBottom);
      });
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });

    const targets = items
      .map((i) => document.getElementById(i.id))
      .filter((el): el is HTMLElement => el !== null);
    const io = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) setActive(entry.target.id);
        }
      },
      { rootMargin: "-45% 0px -50% 0px" },
    );
    targets.forEach((t) => io.observe(t));

    return () => {
      cancelAnimationFrame(frame);
      window.removeEventListener("scroll", onScroll);
      io.disconnect();
    };
  }, [items]);

  return (
    <nav className={`secnav${visible ? " show" : ""}`} aria-label="Jump to section">
      <ul>
        {items.map((item) => (
          <li key={item.id}>
            <a
              href={`#${item.id}`}
              aria-label={item.label}
              aria-current={active === item.id ? "true" : undefined}
              className={active === item.id ? "active" : undefined}
            >
              <Icon name={item.icon} size={18} />
              <span className="secnav-tip" aria-hidden="true">
                {item.label}
              </span>
            </a>
          </li>
        ))}
      </ul>
    </nav>
  );
}
