import { QueryClient } from "@tanstack/react-query";
import { createRouter, rootRouteId } from "@tanstack/react-router";
import { describe, expect, it } from "vitest";

import { NAV, PHASE_NAMES, findNavItem } from "@/lib/nav";
import { routeTree } from "@/routeTree.gen";

describe("navigation registry", () => {
  const router = createRouter({ routeTree, context: { queryClient: new QueryClient() } });
  const leaf = (path: string) => router.matchRoutes(path).at(-1)?.routeId;

  it("every sidebar entry opens a working screen or the labelled planned page", () => {
    for (const section of NAV) {
      for (const item of section.items) {
        if (item.live) {
          expect(leaf(item.live), item.live).not.toBe(rootRouteId);
          expect(leaf(item.live), item.live).not.toContain("planned");
        } else {
          expect(leaf(`/planned/${section.slug}/${item.slug}`)).toBe("/_authenticated/_app/planned/$section/$screen");
          expect(findNavItem(section.slug, item.slug)?.item.title).toBe(item.title);
        }
      }
    }
  });

  it("screens marked as working belong to Phase 1 and planned screens name a later phase", () => {
    for (const item of NAV.flatMap((s) => s.items)) {
      expect(PHASE_NAMES[item.phase], item.title).toBeDefined();
      if (item.live) expect(item.phase, item.title).toBe(1);
      else expect(item.phase, item.title).toBeGreaterThan(1);
    }
  });

  it("has no duplicate screen addresses inside a section", () => {
    for (const section of NAV) {
      const slugs = section.items.map((i) => i.slug);
      expect(new Set(slugs).size, section.title).toBe(slugs.length);
    }
  });
});
