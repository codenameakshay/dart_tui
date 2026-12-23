// Fails when the site or a README names something that is not there: a page, a
// recording, an example, a version, or a count that went out of date.
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { blocks } from "../content/blocks.ts";
import { components } from "../content/components.ts";
import { examples } from "../content/examples.ts";
import { guides } from "../content/guides.ts";
import { howTo } from "../content/how-to.ts";
import {
  guideGroups,
  type Category,
  type DocEntry,
} from "../content/index.ts";
import { projects, type Project } from "../content/made-with.ts";
import { parseChangelog } from "./changelog.ts";
import { slugifyHeading } from "./navigation.ts";
import { siteConfig } from "./utils.ts";

const root = join(import.meta.dirname, "../..");
const read = (path: string) => readFileSync(join(root, path), "utf8");
const readme = read("README.md");
const exampleReadme = read("example/README.md");
const websiteReadme = read("website/README.md");
const home = read("website/app/page.tsx");
const entries: DocEntry[] = [
  ...components,
  ...blocks,
  ...guides,
  ...howTo,
  ...examples,
];

function walkTsxFiles(dirRel: string): string[] {
  const out: string[] = [];
  const visit = (rel: string) => {
    for (const item of readdirSync(join(root, rel), { withFileTypes: true })) {
      const next = `${rel}/${item.name}`;
      if (item.isDirectory()) {
        visit(next);
      } else if (item.isFile() && item.name.endsWith(".tsx")) {
        out.push(next);
      }
    }
  };
  visit(dirRel);
  return out.sort();
}

const tsxFiles = [
  ...walkTsxFiles("website/app"),
  ...walkTsxFiles("website/components"),
];

const texts: Record<string, string> = {
  "README.md": readme,
  "example/README.md": exampleReadme,
  "website/README.md": websiteReadme,
  ...Object.fromEntries(tsxFiles.map((file) => [file, read(file)])),
  "made-with.ts": JSON.stringify(projects),
  ...Object.fromEntries(
    entries.map((e) => [`${e.category}/${e.slug}`, JSON.stringify(e)]),
  ),
};

const STATIC_ASSET_PATHS = new Set([
  "/changelog/rss.xml",
  "/icon.svg",
  "/og.png",
]);

const README_DISALLOW_RELATIVE = new Set(["README.md", "example/README.md"]);

const REPO_PREFIX = "https://github.com/codenameakshay/dart_tui/";
const SITE_URL_RE = /https:\/\/dart-tui\.vercel\.app([^\s)"'<>\\]*)/g;
const GITHUB_URL_RE =
  /https:\/\/github\.com\/codenameakshay\/dart_tui\/([^\s)"'<>\\`]+)/g;
const SITE_CONFIG_GITHUB_RE = /\$\{siteConfig\.github\}\/([^`"'\s<>]+)/g;
const MARKDOWN_LINK_RE = /\]\(([^)\s]+)\)/g;
const JSX_HREF_QUOTED_RE =
  /\bhref=(?:\{\s*)?(["'])((?:\\.|(?!\1)[^\\])*)\1(?:\s*\})?/g;
const JSX_HREF_TEMPLATE_RE = /\bhref=\{\s*`([^`]*)`\s*\}/g;
const OBJ_HREF_RE = /\bhref\s*:\s*(["'])((?:\\.|(?!\1)[^\\])*)\1/g;
const TUPLE_LINK_RE =
  /\[\s*(["'])(?:\\.|(?!\1)[^\\])*\1\s*,\s*(["'])((?:\/|#)(?:\\.|(?!\2)[^\\])*)\2\s*,?\s*\]/g;
const NAV_CALL_RE =
  /\b(?:go|push)\(\s*(["'])((?:\/|#)(?:\\.|(?!\1)[^\\])*)\1\s*\)/g;

const RECORDING_TOKEN_RE =
  /(?:^|[\s"'(`[{=])((?:https?:\/\/[^\s"'`()<>\\[\]{}]+|[^\s"'`()<>\\[\]{}]*\/)?[A-Za-z0-9][A-Za-z0-9._-]*\.(?:gif|png|webp|jpe?g))(?=$|[\s"'`),;>\\\]}!?]|\.(?!\w))/g;

const escapeRegExp = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/** Compute GitHub GFM heading anchors for a Markdown document. */
export function gfmHeadingSlugs(markdown: string): Set<string> {
  const slugs = new Set<string>();
  const counts = new Map<string, number>();
  let fence: { char: string; len: number } | null = null;

  for (const rawLine of markdown.split(/\r?\n/)) {
    const line = rawLine.trimStart();
    const fenceMatch = /^(`{3,}|~{3,})/.exec(line);
    if (fenceMatch) {
      const char = fenceMatch[1][0];
      const len = fenceMatch[1].length;
      if (!fence) {
        fence = { char, len };
      } else if (fence.char === char && len >= fence.len) {
        fence = null;
      }
      continue;
    }
    if (fence) continue;

    const headingMatch = /^#{1,6}\s+(.+?)(?:\s+#+\s*)?$/.exec(rawLine.trim());
    if (!headingMatch) continue;

    const plain = headingMatch[1]
      .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
      .replace(/\\([\\`*_{}[\]()#+\-.!])/g, "$1")
      .replace(/[`*]/g, "");

    const base = plain
      .trim()
      .toLowerCase()
      .replace(/[^\p{L}\p{N}\s_-]/gu, "")
      .replace(/ /g, "-");

    if (!base) continue;
    const seen = counts.get(base) ?? 0;
    counts.set(base, seen + 1);
    slugs.add(seen === 0 ? base : `${base}-${seen}`);
  }
  return slugs;
}

export function buildSitePages(): Map<string, string[]> {
  const pages = new Map<string, string[]>(
    ["/", "/components", "/blocks", "/guides", "/examples", "/made-with"].map(
      (p) => [p, []],
    ),
  );
  pages.set(
    "/changelog",
    parseChangelog(read("CHANGELOG.md")).map((v) => v.slug),
  );
  for (const e of entries) {
    const headings = (e.blocks ?? []).flatMap((b) =>
      b.type === "heading" ? [slugifyHeading(b.text)] : [],
    );
    pages.set(`/${e.category}/${e.slug}`, headings);
  }
  return pages;
}

function checkGitHubRepoTail(
  where: string,
  tail: string,
  repoRoot: string,
  errors: string[],
) {
  if (tail.includes("${")) return;

  const blobOrTree = /^(blob|tree)\/main\/([^#?]+)(?:#([^?]*))?$/.exec(tail);
  if (blobOrTree) {
    const relPath = blobOrTree[2].replace(/\/+$/, "");
    const hash = blobOrTree[3];
    const absPath = join(repoRoot, relPath);
    if (!existsSync(absPath)) {
      errors.push(`${where} links to missing repo path ${REPO_PREFIX}${tail}`);
      return;
    }
    if (hash !== undefined && relPath.endsWith(".md")) {
      const slugs = gfmHeadingSlugs(readFileSync(absPath, "utf8"));
      if (!hash || !slugs.has(hash)) {
        errors.push(
          `${where} links to missing Markdown anchor ${REPO_PREFIX}${tail}`,
        );
      }
    }
    return;
  }

  const issueNew = /^issues\/new\?(.*)$/.exec(tail);
  if (issueNew) {
    const template = new URLSearchParams(issueNew[1]).get("template");
    if (template) {
      const templatePath = join(repoRoot, ".github", "ISSUE_TEMPLATE", template);
      if (!existsSync(templatePath)) {
        errors.push(
          `${where} links to missing issue template ${REPO_PREFIX}${tail}`,
        );
      }
    }
  }
}

function checkSiteTarget(
  where: string,
  target: string,
  sourceText: string,
  pages: Map<string, string[]>,
  errors: string[],
) {
  if (target.includes("${")) return;

  const hashIndex = target.indexOf("#");
  const pathPart = hashIndex >= 0 ? target.slice(0, hashIndex) : target;
  const hash = hashIndex >= 0 ? target.slice(hashIndex + 1) : undefined;

  if (pathPart.startsWith("/gifs/")) {
    if (pathPart.length === "/gifs/".length || pathPart.includes("?") || hash !== undefined) {
      errors.push(`${where} has malformed gif path ${target}`);
    }
    return;
  }

  if (hash === undefined && STATIC_ASSET_PATHS.has(pathPart)) {
    return;
  }

  if (pathPart === "" && hash !== undefined) {
    if (where.endsWith("app/layout.tsx") && hash === "content") {
      if (!sourceText.includes('id="content"')) {
        errors.push(`${where} links to #content but has no id="content"`);
      }
      return;
    }
    if (where.endsWith(".md")) {
      const slugs = gfmHeadingSlugs(sourceText);
      if (!hash || !slugs.has(hash)) {
        errors.push(`${where} links to missing Markdown anchor #${hash}`);
      }
      return;
    }
    const ownPath = `/${where}`;
    if (pages.has(ownPath)) {
      if (!hash || !pages.get(ownPath)!.includes(hash)) {
        errors.push(`${where} links to missing anchor ${ownPath}#${hash}`);
      }
      return;
    }
    errors.push(`${where} links to unresolved anchor #${hash}`);
    return;
  }

  if (!pages.has(pathPart)) {
    errors.push(`${where} links to unknown site path ${target}`);
    return;
  }

  if (hash !== undefined) {
    if (!hash || !pages.get(pathPart)!.includes(hash)) {
      errors.push(`${where} links to missing anchor ${pathPart}#${hash}`);
    }
  }
}

/** Find every broken site link, anchor, or GitHub repo link across sources. */
export function findBrokenLinks(
  sources: Record<string, string>,
  pages: Map<string, string[]>,
  repoRoot = root,
): string[] {
  const errors: string[] = [];

  for (const [where, text] of Object.entries(sources)) {
    const isTsx = where.endsWith(".tsx");

    // 1. Full site URLs (https://dart-tui.vercel.app...)
    for (const [, tail = ""] of text.matchAll(SITE_URL_RE)) {
      const target = tail === "" ? "/" : tail;
      checkSiteTarget(where, target, text, pages, errors);
    }

    // 2. Full GitHub repo URLs and ${siteConfig.github}/... templates
    for (const [, tail] of text.matchAll(GITHUB_URL_RE)) {
      checkGitHubRepoTail(where, tail, repoRoot, errors);
    }
    for (const [, tail] of text.matchAll(SITE_CONFIG_GITHUB_RE)) {
      checkGitHubRepoTail(where, tail, repoRoot, errors);
    }

    // 3. Markdown links ](dest) (skipped in TSX source comments)
    if (!isTsx) {
      for (const [, dest] of text.matchAll(MARKDOWN_LINK_RE)) {
        if (/^(?:https?:|mailto:)/i.test(dest)) continue;
        if (dest.startsWith("/")) {
          if (README_DISALLOW_RELATIVE.has(where)) {
            errors.push(
              `${where} uses bare relative site link ${dest} (use ${siteConfig.url}${dest})`,
            );
          } else {
            checkSiteTarget(where, dest, text, pages, errors);
          }
          continue;
        }
        if (dest.startsWith("#")) {
          checkSiteTarget(where, dest, text, pages, errors);
          continue;
        }
        errors.push(`${where} has unsupported relative link ${dest}`);
      }
    }

    // 4. JSX href="...", href='...', href={"/..."}, href={'...'}, href={`...`}
    for (const [, , dest] of text.matchAll(JSX_HREF_QUOTED_RE)) {
      if (dest.startsWith("/") || dest.startsWith("#")) {
        checkSiteTarget(where, dest, text, pages, errors);
      }
    }
    for (const [, dest] of text.matchAll(JSX_HREF_TEMPLATE_RE)) {
      if (dest.includes("${")) continue;
      if (dest.startsWith("/") || dest.startsWith("#")) {
        checkSiteTarget(where, dest, text, pages, errors);
      }
    }

    // 5. Object config links { href: "/..." } and tuples ["Label", "/..."]
    for (const [, , dest] of text.matchAll(OBJ_HREF_RE)) {
      if (dest.startsWith("/") || dest.startsWith("#")) {
        checkSiteTarget(where, dest, text, pages, errors);
      }
    }
    for (const [, , , dest] of text.matchAll(TUPLE_LINK_RE)) {
      checkSiteTarget(where, dest, text, pages, errors);
    }

    // 6. Programmatic navigation calls go("/...") / router.push("/...") in TSX
    if (isTsx) {
      for (const [, , dest] of text.matchAll(NAV_CALL_RE)) {
        checkSiteTarget(where, dest, text, pages, errors);
      }
    }
  }

  return errors;
}

const BARE_RECORDING_RE = /^[A-Za-z0-9][A-Za-z0-9._-]*\.(?:gif|png)$/;

/** Validate structural gif/image fields on content entries and projects. */
export function findBrokenStructuralRecordings(
  docEntries: readonly DocEntry[],
  projectList: readonly Project[],
  repoRoot = root,
): string[] {
  const errors: string[] = [];
  const checkBareGif = (where: string, value: string) => {
    if (!BARE_RECORDING_RE.test(value)) {
      errors.push(
        `${where} has invalid recording filename "${value}" (must be a bare .gif or .png filename)`,
      );
      return;
    }
    if (!existsSync(join(repoRoot, "website/public/gifs", value))) {
      errors.push(`${where} points to missing recording ${value}`);
    }
  };

  for (const e of docEntries) {
    if (e.gif !== undefined) {
      checkBareGif(`${e.category}/${e.slug}.gif`, e.gif);
    }
    for (const [i, b] of (e.blocks ?? []).entries()) {
      if (b.type === "gif") {
        checkBareGif(`${e.category}/${e.slug}.blocks[${i}].src`, b.src);
      }
    }
  }
  for (const p of projectList) {
    if (p.gif !== undefined) {
      checkBareGif(`made-with.ts/${p.name}.gif`, p.gif);
    }
  }
  return errors;
}

function extractTsxStringLiterals(src: string): string {
  const chunks: string[] = [];
  for (const [m] of src.matchAll(
    /"(?:\\.|[^"\\\r\n])*"|'(?:\\.|[^'\\\r\n])*'/g,
  )) {
    chunks.push(m);
  }
  for (const [, body] of src.matchAll(/`((?:\\.|[^`\\])*)`/g)) {
    chunks.push(`"${body.replace(/\$\{[^}]*\}/g, " ")}"`);
  }
  return chunks.join("\n");
}

/** Find missing or malformed image/recording filenames referenced in text. */
export function findBrokenRecordings(
  sources: Record<string, string>,
  repoRoot = root,
): string[] {
  const errors: string[] = [];
  const siteGifPrefix = `${siteConfig.url}/gifs/`;

  for (const [where, rawText] of Object.entries(sources)) {
    const text = where.endsWith(".tsx")
      ? extractTsxStringLiterals(rawText)
      : rawText;
    for (const [, token] of text.matchAll(RECORDING_TOKEN_RE)) {
      // The image how-to and block snippets show a reader's own file `cover.png`.
      if (token === "cover.png") continue;

      // og.png lives in website/public/og.png, not website/public/gifs/.
      if (
        token === "og.png" ||
        token === "/og.png" ||
        token === "public/og.png" ||
        token === "website/public/og.png" ||
        token === `${siteConfig.url}/og.png`
      ) {
        if (!existsSync(join(repoRoot, "website/public/og.png"))) {
          errors.push(`${where} names missing og.png (${token})`);
        }
        continue;
      }

      let bareName: string | null = null;
      if (token.startsWith(siteGifPrefix)) {
        bareName = token.slice(siteGifPrefix.length);
      } else if (token.startsWith("/gifs/")) {
        bareName = token.slice("/gifs/".length);
      } else if (!token.includes("/")) {
        bareName = token;
      }

      if (!bareName || bareName.includes("/")) {
        errors.push(`${where} has invalid recording path ${token}`);
        continue;
      }
      if (!existsSync(join(repoRoot, "website/public/gifs", bareName))) {
        errors.push(`${where} shows missing recording ${token}`);
      }
    }
  }

  return errors;
}

test("versions follow pubspec.yaml", () => {
  const version = read("pubspec.yaml").match(/^version: (.+)$/m)![1].trim();
  assert.equal(siteConfig.version, version);
  const installation = JSON.stringify(
    guides.find((e) => e.slug === "installation"),
  );
  assert.match(
    installation,
    new RegExp(`dart_tui: \\^${escapeRegExp(version)}(?![0-9.])`),
  );
});

test("no doc page has duplicate heading ids", () => {
  for (const e of entries) {
    const seen = new Set<string>();
    for (const b of e.blocks ?? []) {
      if (b.type !== "heading") continue;
      const id = slugifyHeading(b.text);
      assert.ok(
        id.length > 0,
        `${e.category}/${e.slug} heading "${b.text}" has empty id`,
      );
      assert.ok(
        !seen.has(id),
        `${e.category}/${e.slug} has duplicate heading id #${id}`,
      );
      seen.add(id);
    }
  }
});

test("links to pages of the site and repo work", () => {
  const pages = buildSitePages();
  assert.ok(
    (pages.get("/changelog")?.length ?? 0) > 0,
    "/changelog should have parsed release anchors",
  );
  const broken = findBrokenLinks(texts, pages);
  assert.deepEqual(broken, []);
});

test("related pages exist without duplicates or self-references", () => {
  const slugs = new Set(entries.map((e) => e.slug));
  assert.equal(slugs.size, entries.length, "two pages have the same slug");
  for (const e of entries) {
    const seen = new Set<string>();
    for (const slug of e.related ?? []) {
      assert.ok(slugs.has(slug), `${e.slug} is related to unknown ${slug}`);
      assert.notEqual(slug, e.slug, `${e.slug} is related to itself`);
      assert.ok(
        !seen.has(slug),
        `${e.slug} lists related "${slug}" more than once`,
      );
      seen.add(slug);
    }
  }
});

test("entries match the category of their list", () => {
  const groups: [string, DocEntry[], Category][] = [
    ["components", components, "components"],
    ["blocks", blocks, "blocks"],
    ["guides", guides, "guides"],
    ["howTo", howTo, "guides"],
    ["examples", examples, "examples"],
  ];
  for (const [listName, list, expected] of groups) {
    for (const e of list) {
      assert.equal(
        e.category,
        expected,
        `${listName}/${e.slug} has category "${e.category}", expected "${expected}"`,
      );
    }
  }
});

test("every guide is in exactly one group", () => {
  const allGuides = [...guides, ...howTo];
  const expectedSlugs = new Set(allGuides.map((e) => e.slug));
  assert.equal(expectedSlugs.size, allGuides.length, "duplicate guide slug");

  const seen = new Map<string, string>();
  for (const group of guideGroups) {
    assert.ok(group.items.length > 0, `guide group "${group.title}" is empty`);
    for (const item of group.items) {
      assert.ok(
        expectedSlugs.has(item.slug),
        `guideGroups["${group.title}"] has unknown guide "${item.slug}"`,
      );
      assert.ok(
        !seen.has(item.slug),
        `guide "${item.slug}" appears in both "${seen.get(item.slug)}" and "${group.title}"`,
      );
      seen.set(item.slug, group.title);
    }
  }
  for (const slug of expectedSlugs) {
    assert.ok(seen.has(slug), `guide "${slug}" is missing from guideGroups`);
  }
  assert.equal(seen.size, expectedSlugs.size);
});

test("recordings and og.png exist and are valid", () => {
  assert.deepEqual(findBrokenStructuralRecordings(entries, projects), []);
  assert.deepEqual(findBrokenRecordings(texts), []);

  const ogPath = join(root, "website/public/og.png");
  assert.ok(existsSync(ogPath), "website/public/og.png must exist");
  const png = readFileSync(ogPath);
  assert.ok(png.length >= 24, "og.png is too small to be a PNG");
  assert.deepEqual(
    [...png.subarray(0, 8)],
    [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
    "og.png must have a valid PNG signature",
  );
  assert.equal(png.subarray(12, 16).toString("ascii"), "IHDR");
  assert.equal(png.readUInt32BE(16), 1200, "og.png width must be 1200");
  assert.equal(png.readUInt32BE(20), 630, "og.png height must be 630");
});

test("examples on the site and in examples-src match example/ in both directions", () => {
  const dir = "website/content/examples-src";
  const srcFiles = readdirSync(join(root, dir)).sort();
  const exampleSlugs = new Set(examples.map((e) => e.slug));
  const srcSlugs = new Set<string>();

  for (const file of srcFiles) {
    assert.ok(file.endsWith(".dart"), `${dir}/${file} must be a .dart file`);
    const slug = file.slice(0, -".dart".length);
    assert.ok(
      exampleSlugs.has(slug),
      `${dir}/${file} has no matching entry in website/content/examples.ts`,
    );
    srcSlugs.add(slug);
    const original = `example/${file.replaceAll("-", "_")}`;
    assert.equal(read(`${dir}/${file}`), read(original), original);
  }

  for (const e of examples) {
    assert.ok(
      srcSlugs.has(e.slug),
      `example "${e.slug}" is missing ${dir}/${e.slug}.dart`,
    );
  }
});

test("the example list has every example including subdirectories", () => {
  for (const entry of readdirSync(join(root, "example"), {
    withFileTypes: true,
  })) {
    if (entry.isFile()) {
      // It only prints a line, for measuring how fast a program starts.
      if (!entry.name.endsWith(".dart") || entry.name === "bench_quick_exit.dart") {
        continue;
      }
      assert.ok(exampleReadme.includes(`example/${entry.name}`), entry.name);
    } else if (
      entry.isDirectory() &&
      entry.name !== "tapes" &&
      entry.name !== "test"
    ) {
      for (const sub of readdirSync(join(root, "example", entry.name), {
        withFileTypes: true,
      })) {
        if (!sub.isFile() || !sub.name.endsWith(".dart")) continue;
        const rel = `example/${entry.name}/${sub.name}`;
        assert.ok(exampleReadme.includes(rel), rel);
      }
    }
  }

  for (const [where, text] of Object.entries(texts)) {
    // It links to files of other packages.
    if (where === "guides/choosing-a-dart-terminal-package") continue;
    for (const [path] of text.matchAll(/\bexample\/[A-Za-z0-9_/-]+\.dart\b/g)) {
      if (path === "example/my_feature.dart") continue;
      if (path === "example/counter.dart") continue; // a file of the reader
      assert.ok(existsSync(join(root, path)), `${where} names ${path}`);
    }
  }
});

test("the README links to every component", () => {
  for (const e of components) {
    assert.ok(readme.includes(`/components/${e.slug})`), e.slug);
  }
});

test("no counts that go out of date", () => {
  const count =
    /\b\d+\+? (?:[a-z-]+ ){0,2}(?:components|examples|guides|starters|presets|tests|themes|blocks|widgets|templates|prompts)\b/i;
  for (const [where, text] of Object.entries({
    ...texts,
    "website/content/registry.ts": read("website/content/registry.ts"),
    "lib/utils.ts": siteConfig.description,
  })) {
    // The comparison page gives the numbers of one day, with their date.
    if (where === "guides/choosing-a-dart-terminal-package") continue;
    assert.doesNotMatch(text, count, where);
  }
});

test("the comparison page and its guide say the same", () => {
  const guide = guides.find(
    (e) => e.slug === "choosing-a-dart-terminal-package",
  )!;
  const site = [
    guide.description,
    ...guide.blocks!.flatMap((b) => {
      if (b.type === "table") return [...b.headers, ...b.rows.flat()];
      if (b.type === "heading") return [b.text];
      if (b.type === "code") return [b.code];
      return "md" in b ? [b.md] : [];
    }),
  ].join("\n");
  const page = read("docs/choosing-a-dart-terminal-package.md");

  assert.ok(
    !site.includes("#where-dart_tui-is"),
    "site guide must not contain the underscore #where-dart_tui-is anchor",
  );
  assert.ok(
    !site.includes(siteConfig.url),
    "site guide should use internal paths rather than siteConfig.url",
  );
  assert.doesNotMatch(
    page,
    /\]\(\/(?:guides|components|blocks|examples|made-with|changelog)(?:\/|[)#?])/,
    "docs comparison page must not use bare relative site links",
  );

  const words = (s: string) =>
    s
      .replace(/^\|[-|]+\|$|^#+ |^- |^```\w*$/gm, " ")
      .replaceAll("|", " ")
      .split(/\s+/)
      .filter(Boolean);
  const normalizedPage = page
    .replace(/^# .*\n/, "")
    .replaceAll(siteConfig.url, "")
    .replaceAll("#where-dart_tui-is", "#where-dart-tui-is");

  assert.deepEqual(words(site), words(normalizedPage));

  // "compares dart_tui with six other packages", "Compare seven ... packages".
  const packages = page
    .split("## What each one is")[1]
    .split("\n## ")[0]
    .match(/^\| (?!Package)[a-z_]+ \|/gm)!;
  assert.equal(packages.length, 7);
  assert.match(readme, /with six other packages/);
  assert.match(home, /Compare seven Dart terminal packages/);
});

// Negative self-tests: prove the validators fail on broken inputs instead of
// silently skipping them.

test("link validator rejects broken site paths, anchors, README relative links, and GitHub links", () => {
  const pages = buildSitePages();

  const brokenCases: [string, string, string][] = [
    ["uppercase path", "guides/get-started", "[bad](/Guides/get-started)"],
    ["underscore path", "guides/get-started", "[bad](/guides/ask_for_a_date)"],
    [
      "underscore anchor in site",
      "guides/choosing-a-dart-terminal-package",
      "[bad](#where-dart_tui-is-weaker)",
    ],
    ["query string", "guides/get-started", "[bad](/guides/get-started?foo=1)"],
    ["gifstypo path", "guides/get-started", "[bad](/gifstypo)"],
    ["dot path", "guides/get-started", "[bad](/missing.html)"],
    ["digits-first path", "guides/get-started", "[bad](/404-page)"],
    ["missing changelog anchor", "guides/get-started", "[bad](/changelog#99-0-0)"],
    [
      "bare relative link in README.md",
      "README.md",
      "[bad](/components/spinner)",
    ],
    [
      "bare relative link in example/README.md",
      "example/README.md",
      "[bad](/components/spinner)",
    ],
    [
      "missing self-anchor in README.md",
      "README.md",
      "# Title\n\n[bad](#no-such-heading)",
    ],
    [
      "missing GitHub repo file",
      "README.md",
      "See [missing](https://github.com/codenameakshay/dart_tui/blob/main/NO_SUCH_FILE.md)",
    ],
    [
      "missing GitHub Markdown anchor",
      "README.md",
      "See [missing](https://github.com/codenameakshay/dart_tui/blob/main/CHANGELOG.md#no-such-anchor)",
    ],
    [
      "missing GitHub issue template",
      "website/app/made-with/page.tsx",
      "const x = `${siteConfig.github}/issues/new?template=missing.yml`;",
    ],
    [
      "JSX href uppercase",
      "website/app/page.tsx",
      `<Link href="/Guides/get-started">bad</Link>`,
    ],
    [
      "JSX braced single-quoted href",
      "website/app/page.tsx",
      `<Link href={'/guides/ask_for_a_date'}>bad</Link>`,
    ],
    [
      "multi-line tuple link",
      "website/app/page.tsx",
      `const x = [\n  "Label",\n  "/guides/missing",\n];`,
    ],
    [
      "object config href",
      "website/components/site-header.tsx",
      `const nav = [{ label: "Bad", href: "/guides/missing" }];`,
    ],
  ];

  for (const [label, where, sample] of brokenCases) {
    const errors = findBrokenLinks({ [where]: sample }, pages);
    assert.ok(
      errors.length > 0,
      `expected link validator to reject ${label} (${sample})`,
    );
  }

  // Sanity check that valid counterparts pass.
  assert.deepEqual(
    findBrokenLinks(
      {
        "guides/get-started":
          "[ok](/changelog#3-6-0) [ok](/components/spinner)",
        "README.md":
          "# Real heading\n\n[self](#real-heading) [site](https://dart-tui.vercel.app/components/spinner) [notes](https://github.com/codenameakshay/dart_tui/blob/main/CHANGELOG.md#300---2026-10-17)",
      },
      pages,
    ),
    [],
  );
});

test("recording validator rejects broken names, prefixes, and extensions", () => {
  const brokenSamples = [
    "broken-spinner.gif",
    "2spinner.gif",
    "/spinner.gif",
    "demo-2.gif",
    "discover.png",
    "missing.webp",
  ];

  for (const sample of brokenSamples) {
    for (const snippet of [sample, `See "${sample}" here.`, `![x](${sample})`]) {
      const errors = findBrokenRecordings({ "guides/get-started": snippet });
      assert.ok(
        errors.length > 0,
        `expected recording validator to reject "${sample}" in ${snippet}`,
      );
    }
  }

  // Structural validation also rejects leading slashes and disallowed extensions.
  const structuralErrors = findBrokenStructuralRecordings(
    [
      {
        slug: "bad",
        name: "Bad",
        category: "components",
        tagline: "t",
        description: "d",
        gif: "/spinner.gif",
        blocks: [{ type: "gif", src: "missing.webp" }],
      },
    ],
    [],
  );
  assert.equal(structuralErrors.length, 2);

  // Valid counterparts pass, including TSX property access like entry.gif.
  assert.deepEqual(
    findBrokenRecordings({
      "guides/get-started":
        'Use "cover.png", "/gifs/start.gif", "public/og.png", and "spinner.gif".',
      "website/components/example.tsx":
        'const ok = Boolean(entry.gif); const x = <Image src={`/gifs/${entry.gif}`} />; const y = <Image src="/gifs/start.gif" />;',
    }),
    [],
  );

  // Broken paths in TSX string literals are still rejected.
  assert.ok(
    findBrokenRecordings({
      "website/app/page.tsx": '<Image src="/spinner.gif" />',
    }).length > 0,
  );
  assert.ok(
    findBrokenRecordings({
      "website/app/page.tsx": '<Image src="/gifs/broken-spinner.gif" />',
    }).length > 0,
  );
});
