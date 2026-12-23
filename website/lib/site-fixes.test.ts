// Unit and regression tests for navigation, metadata, syntax highlighting, and
// UI/accessibility fixes across the website.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { highlight } from "./highlight.ts";
import {
  defaultSiteMetadata,
  notFoundMetadata,
  pageMetadata,
} from "./metadata.ts";
import {
  formatSocialTitle,
  isActivePath,
  isExactPath,
  nextTabIndex,
  resolveActiveTab,
  shouldUsePreviewTabs,
  slugifyHeading,
} from "./navigation.ts";

const websiteRoot = join(import.meta.dirname, "..");
const readWeb = (rel: string) => readFileSync(join(websiteRoot, rel), "utf8");

// ---------------------------------------------------------------------------
// 1. navigation.ts behavior
// ---------------------------------------------------------------------------

test("isActivePath matches exact and descendant routes without prefix collisions", () => {
  assert.equal(isActivePath("/guides", "/guides"), true);
  assert.equal(isActivePath("/guides/testing", "/guides"), true);
  assert.equal(isActivePath("/guides-old", "/guides"), false);
  assert.equal(isActivePath("/guides2", "/guides"), false);
  assert.equal(isActivePath("/", "/"), true);
  assert.equal(isActivePath("/guides", "/"), false);
});

test("isExactPath matches only the exact route", () => {
  assert.equal(isExactPath("/guides", "/guides"), true);
  assert.equal(isExactPath("/guides/testing", "/guides"), false);
  assert.equal(isExactPath("/", "/"), true);
});

test("resolveActiveTab preserves valid active tab and falls back cleanly", () => {
  const tabs = [{ id: "preview" }, { id: "code-0" }];
  assert.equal(resolveActiveTab(tabs, "code-0"), "code-0");
  assert.equal(resolveActiveTab(tabs, "removed-tab"), "preview");
  assert.equal(resolveActiveTab(tabs, undefined), "preview");
  assert.equal(resolveActiveTab([], "preview"), undefined);
});

test("nextTabIndex handles arrow wrap, Home, End, unknown keys, and empty lists", () => {
  assert.equal(nextTabIndex(0, 3, "ArrowRight"), 1);
  assert.equal(nextTabIndex(2, 3, "ArrowRight"), 0);
  assert.equal(nextTabIndex(0, 3, "ArrowLeft"), 2);
  assert.equal(nextTabIndex(2, 3, "ArrowLeft"), 1);
  assert.equal(nextTabIndex(2, 3, "Home"), 0);
  assert.equal(nextTabIndex(0, 3, "End"), 2);
  assert.equal(nextTabIndex(1, 3, "Enter"), null);
  assert.equal(nextTabIndex(0, 0, "ArrowRight"), null);
});

test("shouldUsePreviewTabs only enables tabs when both GIF and snippets exist", () => {
  assert.equal(shouldUsePreviewTabs(true, 0), false);
  assert.equal(shouldUsePreviewTabs(true, 1), true);
  assert.equal(shouldUsePreviewTabs(true, 2), true);
  assert.equal(shouldUsePreviewTabs(false, 0), false);
  assert.equal(shouldUsePreviewTabs(false, 2), false);
});

test("slugifyHeading strips underscores and punctuation into hyphenated slugs", () => {
  assert.equal(
    slugifyHeading("Where dart_tui is weaker"),
    "where-dart-tui-is-weaker",
  );
  assert.equal(
    slugifyHeading("  Pipes, CI & Windows! "),
    "pipes-ci-windows",
  );
  assert.equal(slugifyHeading("Model–Update–View"), "model-update-view");
});

test("formatSocialTitle appends site name only when not already present", () => {
  assert.equal(formatSocialTitle("Spinner", "dart_tui"), "Spinner | dart_tui");
  assert.equal(
    formatSocialTitle("Made with dart_tui", "dart_tui"),
    "Made with dart_tui",
  );
  assert.equal(
    formatSocialTitle("dart_tui: Build terminal programs in Dart", "dart_tui"),
    "dart_tui: Build terminal programs in Dart",
  );
});

// ---------------------------------------------------------------------------
// 2. metadata.ts + layout.tsx + not-found.tsx + made-with/page.tsx
// ---------------------------------------------------------------------------

test("pageMetadata formats social titles and sets Twitter image alt text", () => {
  const spinner = pageMetadata("/components/spinner", "Spinner", "desc");
  assert.equal(spinner.title, "Spinner");
  assert.equal(spinner.alternates?.canonical, "/components/spinner");
  assert.equal(spinner.openGraph?.title, "Spinner | dart_tui");
  assert.equal(spinner.openGraph?.url, "/components/spinner");
  assert.equal(spinner.twitter?.title, "Spinner | dart_tui");

  const twImages = spinner.twitter?.images;
  assert.ok(Array.isArray(twImages) && twImages.length > 0);
  const firstImg = twImages[0];
  assert.ok(
    typeof firstImg === "object" &&
      firstImg !== null &&
      "alt" in firstImg &&
      typeof firstImg.alt === "string" &&
      firstImg.alt.length > 0,
    "twitter.images[0] must include non-empty alt text",
  );

  const madeWith = pageMetadata("/made-with", "Made with dart_tui", "desc");
  assert.equal(madeWith.openGraph?.title, "Made with dart_tui");
  assert.equal(madeWith.twitter?.title, "Made with dart_tui");
});

test("defaultSiteMetadata omits page-specific URL and alternates", () => {
  const meta = defaultSiteMetadata(
    "dart_tui: Build terminal programs in Dart",
    "desc",
  );
  assert.equal(meta.alternates, undefined);
  assert.equal(meta.openGraph?.url, undefined);
  assert.equal(
    meta.openGraph?.title,
    "dart_tui: Build terminal programs in Dart",
  );
  assert.equal(
    meta.twitter?.title,
    "dart_tui: Build terminal programs in Dart",
  );
});

test("notFoundMetadata sets noindex, omits URL, and formats social titles", () => {
  const meta = notFoundMetadata();
  assert.equal(meta.title, "Page not found");
  assert.equal(meta.alternates, undefined);
  assert.equal(meta.openGraph?.url, undefined);
  assert.equal(meta.openGraph?.title, "Page not found | dart_tui");
  assert.equal(meta.twitter?.title, "Page not found | dart_tui");
  assert.ok(
    typeof meta.robots === "object" &&
      meta.robots !== null &&
      meta.robots.index === false,
    "notFoundMetadata must set robots.index = false",
  );
});

test("layout, not-found, and made-with pages wire metadata helpers correctly", () => {
  const layout = readWeb("app/layout.tsx");
  assert.match(layout, /\bdefaultSiteMetadata\(/);
  assert.doesNotMatch(layout, /\bpageMetadata\(\s*["']\/["']/);

  const notFound = readWeb("app/not-found.tsx");
  assert.match(notFound, /export\s+const\s+metadata\s*=\s*notFoundMetadata\(\)/);

  const madeWith = readWeb("app/made-with/page.tsx");
  assert.match(
    madeWith,
    /title:\s*\{\s*absolute:\s*["']Made with dart_tui["']\s*\}/,
  );
});

// ---------------------------------------------------------------------------
// 3. highlight.ts diff grammar support
// ---------------------------------------------------------------------------

test("highlight renders diff additions and deletions with distinct token colours", async () => {
  const sample = "-old line\n+new line";
  const diffHtml = await highlight(sample, "diff");
  const textHtml = await highlight(sample, "text");

  assert.notEqual(
    diffHtml,
    textHtml,
    "diff highlighting must not fall back to plain text",
  );

  const extractLineStyle = (html: string, text: string): string => {
    const escaped = text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const match = html.match(
      new RegExp(`<span style="([^"]+)">[^<]*${escaped}[^<]*<\\/span>`),
    );
    assert.ok(match, `expected highlighted span for "${text}" in:\n${html}`);
    return match[1];
  };

  const deletedStyle = extractLineStyle(diffHtml, "old line");
  const addedStyle = extractLineStyle(diffHtml, "new line");
  assert.match(deletedStyle, /--shiki-light:/);
  assert.match(deletedStyle, /--shiki-dark:/);
  assert.match(addedStyle, /--shiki-light:/);
  assert.match(addedStyle, /--shiki-dark:/);
  assert.notEqual(
    deletedStyle,
    addedStyle,
    "diff deleted and added lines must have distinct colour styles",
  );
});

// ---------------------------------------------------------------------------
// 4. UI & accessibility regression checks
// ---------------------------------------------------------------------------

test("globals.css caps animation-iteration-count under prefers-reduced-motion", () => {
  const css = readWeb("app/globals.css");
  const block = css.match(
    /@media\s*\(\s*prefers-reduced-motion:\s*reduce\s*\)\s*\{[\s\S]*?\n\}/,
  );
  assert.ok(block, "expected @media (prefers-reduced-motion: reduce) block");
  assert.match(block[0], /animation-iteration-count:\s*1\s*!important/);
});

test("DocPage and PreviewTabs implement accessible WAI-ARIA tabs", () => {
  const docPage = readWeb("components/doc-page.tsx");
  assert.match(docPage, /\bshouldUsePreviewTabs\(/);

  const previewTabs = readWeb("components/preview-tabs.tsx");
  assert.match(previewTabs, /role="tablist"/);
  assert.match(previewTabs, /role="tab"/);
  assert.match(previewTabs, /aria-selected=/);
  assert.match(previewTabs, /aria-controls=/);
  assert.match(previewTabs, /role="tabpanel"/);
  assert.match(previewTabs, /aria-labelledby=/);
  assert.match(previewTabs, /tabs\.length\s*===\s*0/);
  assert.match(previewTabs, /\bresolveActiveTab\(/);
  assert.match(previewTabs, /\bnextTabIndex\(/);
  assert.doesNotMatch(previewTabs, /role="group"/);
  assert.doesNotMatch(previewTabs, /aria-pressed/);
});

test("scrollable code and table wrappers are keyboard-focusable with inset rings and no Code region landmark", () => {
  const files = [
    "components/code-block.tsx",
    "components/content-blocks.tsx",
    "components/doc-page.tsx",
    "components/markdown-blocks.tsx",
  ];

  for (const file of files) {
    const src = readWeb(file);
    assert.doesNotMatch(
      src,
      /role="region"[^>]*aria-label="Code"|aria-label="Code"[^>]*role="region"/,
      `${file} must not emit role="region" aria-label="Code"`,
    );

    const scrollDivs = [
      ...src.matchAll(/<div\b[^>]*overflow-x-auto[^>]*>/g),
    ];
    assert.ok(
      scrollDivs.length > 0,
      `expected scrollable overflow-x-auto wrapper in ${file}`,
    );
    for (const [tag] of scrollDivs) {
      assert.match(tag, /\btabIndex=\{0\}/, `${file} wrapper missing tabIndex={0}`);
      assert.match(tag, /\bring-inset\b/, `${file} wrapper missing ring-inset`);
    }
  }
});

test("CopyButton guards clipboard availability, catches errors, clears timers, and announces status", () => {
  const src = readWeb("components/copy-button.tsx");
  assert.match(
    src,
    /navigator\.clipboard\?\.writeText|navigator\.clipboard[\s\S]*?\?\.writeText/,
  );
  assert.match(src, /\.catch\(/);
  assert.match(src, /\bclearTimeout\(/);
  assert.match(src, /role="status"/);
});

test("SiteHeader, MobileNav, and SidebarNav keep mobile drawer and landmark navigation wired", () => {
  const mobileNav = readWeb("components/mobile-nav.tsx");
  assert.match(mobileNav, /id="mobile-nav"/);
  for (const route of [
    "/guides",
    "/components",
    "/blocks",
    "/examples",
    "/made-with",
    "/changelog",
  ]) {
    assert.ok(
      mobileNav.includes(`"${route}"`),
      `MobileNav must link to ${route}`,
    );
  }
  assert.match(mobileNav, /<SidebarNav[^>]*label=/);

  const header = readWeb("components/site-header.tsx");
  assert.match(header, /aria-controls="mobile-nav"/);
  assert.match(header, /aria-label="Main"/);
  assert.match(header, /\[pathname\]/);
  assert.match(header, /matchMedia\(\s*["']\(min-width:\s*1024px\)["']\s*\)/);
  assert.match(header, /open-command-menu/);
  assert.match(header, /\[role="dialog"\]/);

  const sidebar = readWeb("components/sidebar.tsx");
  assert.match(sidebar, /label\s*=\s*["']Documentation["']/);
  assert.match(sidebar, /aria-label=\{label\}/);
});

test("CommandMenu uses getEntries, links /made-with, checks k case-insensitively, and hardens window.open", () => {
  const src = readWeb("components/command-menu.tsx");
  assert.match(src, /\bgetEntries\(/);
  assert.match(src, /["']\/made-with["']/);
  assert.match(src, /e\.key\.toLowerCase\(\)\s*===\s*["']k["']/);
  assert.match(
    src,
    /window\.open\([^)]*["']noopener,noreferrer["']/,
  );
});

test("external links in SiteFooter and HomePage use target=_blank and rel=noreferrer", () => {
  for (const [file, minLinks] of [
    ["components/site-footer.tsx", 1],
    ["app/page.tsx", 2],
  ] as const) {
    const src = readWeb(file);
    const anchors = [...src.matchAll(/<a\b[\s\S]*?>/g)];
    assert.ok(
      anchors.length >= minLinks,
      `expected at least ${minLinks} <a> tag(s) in ${file}`,
    );
    for (const [tag] of anchors) {
      assert.match(tag, /target="_blank"/, `${file} <a> missing target="_blank"`);
      assert.match(tag, /rel="noreferrer"/, `${file} <a> missing rel="noreferrer"`);
    }
  }
});

test("ThemeToggle guards unmounted clicks and uses a dynamic aria-label", () => {
  const src = readWeb("components/theme-toggle.tsx");
  assert.match(src, /if\s*\(\s*!mounted\s*\)\s*return;/);
  assert.match(src, /aria-label=\{[\s\S]*mounted[\s\S]*Switch to light theme[\s\S]*Switch to dark theme/);
});

test("ComponentCard marks preview image as decorative with empty alt", () => {
  const src = readWeb("components/component-card.tsx");
  const imageTag = src.match(/<Image\b[\s\S]*?\/>/);
  assert.ok(imageTag, "expected <Image /> in ComponentCard");
  assert.match(imageTag[0], /\balt=""/);
});
