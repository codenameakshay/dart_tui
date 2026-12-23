import assert from "node:assert/strict";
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
  nextTabIndex,
  resolveActiveTab,
  shouldUsePreviewTabs,
  slugifyHeading,
} from "./navigation.ts";

test("isActivePath matches exact and descendant routes without prefix collisions", () => {
  assert.equal(isActivePath("/guides", "/guides"), true);
  assert.equal(isActivePath("/guides/testing", "/guides"), true);
  assert.equal(isActivePath("/guides-old", "/guides"), false);
  assert.equal(isActivePath("/guides2", "/guides"), false);
  assert.equal(isActivePath("/", "/"), true);
  assert.equal(isActivePath("/guides", "/"), false);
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

test("highlight renders powershell with token colours rather than plain text", async () => {
  const sample = '$env:PATH += ";$env:LOCALAPPDATA\\Pub\\Cache\\bin"';
  const psHtml = await highlight(sample, "powershell");
  const textHtml = await highlight(sample, "text");

  assert.notEqual(
    psHtml,
    textHtml,
    "powershell highlighting must not fall back to plain text",
  );
  assert.match(psHtml, /--shiki-light:/);
  assert.match(psHtml, /--shiki-dark:/);
});
