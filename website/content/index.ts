import { components } from "./components.ts";
import { blocks } from "./blocks.ts";
import { guides } from "./guides.ts";
import { howTo } from "./how-to.ts";
import { examples } from "./examples.ts";
import type { Category, DocEntry } from "./registry.ts";

export * from "./registry.ts";

export const allEntries: DocEntry[] = [
  ...components,
  ...blocks,
  ...guides,
  ...howTo,
  ...examples,
];

/** The guides in reading order. Every guide must be in one group. */
export const guideGroups: { title: string; items: DocEntry[] }[] = (
  [
    ["Start", ["get-started", "hot-reload", "installation", "choosing-a-dart-terminal-package", "migrating-from-mason-logger"]],
    [
      "How to",
      [
        "cli-commands",
        "ask-for-a-date",
        "show-markdown",
        "ask-before-you-delete",
        "add-a-command-palette",
        "split-the-screen",
        "show-a-picture",
        "themes",
        "testing",
        "devtools",
        "file-logging",
        "pipes-ci-and-windows",
      ],
    ],
    [
      "How it works",
      [
        "mvu-architecture",
        "commands",
        "program-options",
        "styling",
        "colors-and-gradients",
        "colour-and-terminals",
        "text-and-layout",
        "plain-mode",
        "readline-keys",
        "architecture",
        "performance",
        "examples",
      ],
    ],
  ] as [string, string[]][]
).map(([title, slugs]) => ({
  title,
  items: slugs.map((slug) => {
    const entry = [...guides, ...howTo].find((e) => e.slug === slug);
    if (!entry) throw new Error(`No guide "${slug}"`);
    return entry;
  }),
}));

const byCategory: Record<Category, DocEntry[]> = {
  components: sortEntries(components),
  blocks: sortEntries(blocks),
  guides: guideGroups.flatMap((g) => g.items),
  examples: sortEntries(examples),
};

function sortEntries(entries: DocEntry[]): DocEntry[] {
  return [...entries].sort(
    (a, b) => (a.order ?? 999) - (b.order ?? 999) || a.name.localeCompare(b.name),
  );
}

export function getEntries(category: Category): DocEntry[] {
  return byCategory[category];
}

export function getEntry(
  category: Category,
  slug: string,
): DocEntry | undefined {
  return byCategory[category].find((e) => e.slug === slug);
}

export function getEntryBySlug(slug: string): DocEntry | undefined {
  return allEntries.find((e) => e.slug === slug);
}

/** Prev/next within a category for footer navigation. */
export function getSiblings(category: Category, slug: string) {
  const list = byCategory[category];
  const idx = list.findIndex((e) => e.slug === slug);
  return {
    prev: idx > 0 ? list[idx - 1] : undefined,
    next: idx >= 0 && idx < list.length - 1 ? list[idx + 1] : undefined,
  };
}

export const componentsList = byCategory.components;
export const blocksList = byCategory.blocks;
export const guidesList = byCategory.guides;
export const examplesList = byCategory.examples;
