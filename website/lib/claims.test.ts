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
import { guideGroups } from "../content/index.ts";
import { projects } from "../content/made-with.ts";
import { parseChangelog } from "./changelog.ts";
import { slugifyHeading } from "./navigation.ts";
import { siteConfig } from "./utils.ts";

const root = join(import.meta.dirname, "../..");
const read = (path: string) => readFileSync(join(root, path), "utf8");
const readme = read("README.md");
const exampleReadme = read("example/README.md");
const home = read("website/app/page.tsx");
const entries = [...components, ...blocks, ...guides, ...howTo, ...examples];
const texts: Record<string, string> = {
  "README.md": readme,
  "example/README.md": exampleReadme,
  "app/page.tsx": home,
  ...Object.fromEntries(
    ["mobile-nav", "site-footer", "site-header", "command-menu"].map((f) => [
      f,
      read(`website/components/${f}.tsx`),
    ]),
  ),
  "made-with.ts": JSON.stringify(projects),
  ...Object.fromEntries(
    entries.map((e) => [`${e.category}/${e.slug}`, JSON.stringify(e)]),
  ),
};

test("versions follow pubspec.yaml", () => {
  const version = read("pubspec.yaml").match(/^version: (.+)$/m)![1];
  assert.equal(siteConfig.version, version);
  const installation = JSON.stringify(
    guides.find((e) => e.slug === "installation"),
  );
  assert.match(installation, new RegExp(`dart_tui: \\^${version}`));
});

test("links to pages of the site work", () => {
  const pages = new Map<string, string[]>(
    ["/", "/components", "/blocks", "/guides", "/examples"].map((p) => [p, []]),
  );
  pages.set("/made-with", []);
  const versions = parseChangelog(read("CHANGELOG.md")).map((v) => v.slug);
  pages.set("/changelog", versions);
  for (const e of entries) {
    const headings = (e.blocks ?? []).flatMap((b) =>
      b.type === "heading" ? [slugifyHeading(b.text)] : [],
    );
    pages.set(`/${e.category}/${e.slug}`, headings);
  }
  const link =
    /(?:https:\/\/dart-tui\.vercel\.app|\]\(|href="|", ")(\/[a-zA-Z][\w/-]*)?(#[\w-]+)?(?=[)"\s>\\]|$)/g;
  for (const [where, text] of Object.entries(texts)) {
    for (const [, path = "", hash] of text.matchAll(link)) {
      if (path.startsWith("/gifs")) continue;
      const own = pages.has(`/${where}`) ? `/${where}` : undefined;
      const target = path || (hash ? own : "/");
      if (!target) continue; // an anchor inside a Markdown file
      assert.ok(pages.has(target), `${where} links to ${target}`);
      if (hash) {
        assert.ok(
          pages.get(target)!.includes(hash.slice(1)),
          `${where} links to ${target}${hash}`,
        );
      }
    }
  }
});

test("links to files of the repository work", () => {
  const link = /dart_tui\/(?:blob|tree)\/main\/([\w./-]+)(?:#([\w-]+))?/g;
  for (const [where, text] of Object.entries(texts)) {
    for (const [, path, hash] of text.matchAll(link)) {
      assert.ok(existsSync(join(root, path)), `${where} links to ${path}`);
      if (!hash) continue;
      const anchors = [...read(path).matchAll(/^#+ (.+)$/gm)].map(([, h]) =>
        h.toLowerCase().replace(/[^\w\s-]/g, "").replaceAll(" ", "-"),
      );
      assert.ok(anchors.includes(hash), `${where} links to ${path}#${hash}`);
    }
  }
  assert.ok(existsSync(join(root, ".github/ISSUE_TEMPLATE/made-with.yml")));
});

test("related pages exist", () => {
  const slugs = new Set(entries.map((e) => e.slug));
  assert.equal(slugs.size, entries.length, "two pages have the same slug");
  for (const e of entries) {
    for (const slug of e.related ?? []) {
      assert.ok(slugs.has(slug), `${e.slug} is related to ${slug}`);
    }
  }
});

test("every guide is in one group", () => {
  const grouped = guideGroups.flatMap((g) => g.items.map((e) => e.slug));
  const all = [...guides, ...howTo].map((e) => e.slug);
  assert.deepEqual(grouped.sort(), all.sort());
});

test("recordings exist", () => {
  for (const [where, text] of Object.entries(texts)) {
    for (const [name] of text.matchAll(/[a-z_]+\.(?:gif|png)\b/g)) {
      if (/cover\.png/.test(name)) continue; // a file of the reader
      assert.ok(
        existsSync(join(root, "website/public/gifs", name)),
        `${where} shows ${name}`,
      );
    }
  }
});

test("examples on the site are the ones in example/", () => {
  const dir = "website/content/examples-src";
  for (const file of readdirSync(join(root, dir))) {
    const original = `example/${file.replaceAll("-", "_")}`;
    assert.equal(read(`${dir}/${file}`), read(original), original);
  }
});

test("the example list has every example", () => {
  for (const file of readdirSync(join(root, "example"))) {
    // It only prints a line, for measuring how fast a program starts.
    if (!file.endsWith(".dart") || file === "bench_quick_exit.dart") continue;
    assert.ok(exampleReadme.includes(`example/${file}`), file);
  }
  for (const [where, text] of Object.entries(texts)) {
    // It links to files of other packages.
    if (where === "guides/choosing-a-dart-terminal-package") continue;
    for (const [path] of text.matchAll(/\bexample\/[a-z_/]+\.dart/g)) {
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
    /\b\d+\+? (?:[a-z-]+ ){0,2}(?:components|examples|guides|starters|presets|tests|themes)\b/i;
  for (const [where, text] of Object.entries({
    ...texts,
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
  const words = (s: string) =>
    s
      .replaceAll(siteConfig.url, "")
      .replaceAll("#where-dart_tui-is", "#where-dart-tui-is")
      .replace(/^\|[-|]+\|$|^#+ |^- |^```\w*$/gm, " ")
      .replaceAll("|", " ")
      .split(/\s+/)
      .filter(Boolean);
  const page = read("docs/choosing-a-dart-terminal-package.md");
  assert.deepEqual(words(site), words(page.replace(/^# .*\n/, "")));

  // "compares dart_tui with six other packages", "Compare seven ... packages".
  const packages = page
    .split("## What each one is")[1]
    .split("\n## ")[0]
    .match(/^\| (?!Package)[a-z_]+ \|/gm)!;
  assert.equal(packages.length, 7);
  assert.match(readme, /with six other packages/);
  assert.match(home, /Compare seven Dart terminal packages/);
});
