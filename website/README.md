# dart_tui documentation website

The documentation site for [`dart_tui`](https://pub.dev/packages/dart_tui),
modelled on the structure of [beui.dev](https://beui.dev): a landing page plus
**Components**, **Blocks**, **Guides**, **Examples**, **Made with** and
**Changelog** sections, with a ⌘K command palette, light/dark themes, and
recorded-GIF previews framed as terminal windows.

## Tech stack

- **Next.js 16** (App Router, React 19) — statically prerendered, deploys to Vercel with zero config
- **Tailwind CSS 3** with a Catppuccin-derived palette (matches the library's own GIFs)
- **shiki** for dual-theme Dart/bash/yaml syntax highlighting
- **cmdk** for the ⌘K search, **next-themes** for theming, **lucide-react** for icons

## Local development

```bash
cd website
npm install
npm run dev        # http://localhost:3000
```

```bash
npm run build      # production build (all pages prerendered)
npm run start      # serve the production build
```

## Content model

All documentation is data-driven from a typed registry — no MDX build step:

| File | Contents |
|------|----------|
| `content/components.ts` | The component pages (spinner, table, tree, forms fields, …) |
| `content/blocks.ts` | Higher-level blocks (forms, prompts, gum helpers, canvas, …) |
| `content/guides.ts` | Guides (install, MVU, styling, commands, architecture, …) |
| `content/how-to.ts` | Guides that start from a task, each with one whole program |
| `content/examples.ts` | The example pages. Their code is a copy in `content/examples-src/` |
| `content/made-with.ts` | The projects on `/made-with` |
| `content/index.ts` | The order and the groups of the guides |
| `content/registry.ts` | Shared `DocEntry` / `ContentBlock` types |

Each entry drives one page via `components/doc-page.tsx`. Changes to the
registry update the sidebar, search, index grids and prev/next navigation. You
must also list each new guide in `guideGroups` in `content/index.ts`. Each new
example needs a source copy in `content/examples-src/`. The footer links the
Start and How-to guide groups.

`/changelog` and `/changelog/rss.xml` are built from the repo's root
`CHANGELOG.md` at build time (`lib/changelog-source.ts`), so the build needs
the whole repo checkout, not just `website/`. The parser lives in
`lib/changelog.ts` and `lib/markdown.ts`.

`npm test` runs the tests. `lib/claims.test.ts` fails when a page or a README
links to a page, recording or example that does not exist, when the version is
not the one in `pubspec.yaml`, or when the comparison page and its guide differ.
From the root of the repository, `dart run tool/check_snippets.dart` checks the
Dart code. `public/og.png` is the picture for link previews.

Component previews use the GIFs recorded by the package's own `make gifs`
target, copied into `public/gifs/`.

## Deploying to Vercel

This site lives in the `website/` subdirectory of the `dart_tui` repo. When
importing the repo into Vercel:

1. **Root Directory** → set to `website`
2. Framework preset → **Next.js** (auto-detected)
3. Build command / output → defaults (`next build`)

Keep **Include files outside the root directory in the Build Step** on (the
default): the changelog page reads `../CHANGELOG.md` during the build.

That's it — no environment variables required.

## Regenerating the preview GIFs

The GIFs are produced by the package tooling, not this site. From the repo root:

```bash
make gifs                    # re-record the example GIFs (requires VHS + ffmpeg)
cp example/tapes/output/*.gif website/public/gifs/
```

`make gifs` does not record `pubgrade.gif`. Its tape is in
`apps/pubgrade/tape/`. Run `vhs apps/pubgrade/tape/pubgrade.tape` from the
repository root.
