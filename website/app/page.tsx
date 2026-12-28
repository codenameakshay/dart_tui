import Image from "next/image";
import Link from "next/link";
import { ArrowRight, Github } from "lucide-react";
import { TerminalFrame } from "@/components/terminal-frame";
import { ComponentCard } from "@/components/component-card";
import { CodeBlock } from "@/components/code-block";
import { PreviewTabs } from "@/components/preview-tabs";
import { getEntries } from "@/content";
import { pageMetadata } from "@/lib/metadata";
import { siteConfig } from "@/lib/utils";

export const metadata = {
  ...pageMetadata(
    "/",
    `${siteConfig.name}: ${siteConfig.tagline}`,
    siteConfig.description,
  ),
  title: { absolute: `${siteConfig.name}: ${siteConfig.tagline}` },
};

const start = (path: string) => `dart pub global activate dart_tui
${path}
dart_tui create
cd my_app
dart_tui dev`;

const shells = [
  {
    id: "bash",
    label: "zsh, bash",
    code: start('export PATH="$PATH:$HOME/.pub-cache/bin"'),
  },
  {
    id: "powershell",
    label: "PowerShell",
    code: start('$env:PATH += ";$env:LOCALAPPDATA\\Pub\\Cache\\bin"'),
  },
];

const steps = [
  "You need Dart 3.5 or later. Install dart_tui and press Enter at each question of dart_tui create.",
  "A checklist runs in your terminal. Tick an item or two.",
  "Change the title Checklist in lib/my_app.dart and save. The app changes, and the ticks stay.",
];

const tasks = [
  ["Ask a few questions in a script", "/blocks/prompts"],
  ["Build a tool with commands and tab completion", "/guides/cli-commands"],
  ["Ask for a date, and check the answers", "/guides/ask-for-a-date"],
  ["Show markdown in a pane", "/guides/show-markdown"],
  ["Ask before you delete", "/guides/ask-before-you-delete"],
  ["Let people search your commands", "/guides/add-a-command-palette"],
  ["Split the screen into two panes", "/guides/split-the-screen"],
  ["Show a picture", "/guides/show-a-picture"],
  ["Test your app without a terminal", "/guides/testing"],
  ["Run it in a pipe, in CI or on Windows", "/guides/pipes-ci-and-windows"],
  ["Move from mason_logger, interact or prompts", "/guides/migrating-from-mason-logger"],
  ["See everything", "/guides"],
];

const counter = `import 'package:dart_tui/dart_tui.dart';

void main() async {
  await Program(
    options: [withAltScreen()], // use the whole window
  ).run(CounterModel());
}

final class CounterModel extends Model {
  CounterModel({this.count = 0});
  final int count;

  @override
  (Model, Cmd?) update(Msg msg) => switch (msg) {
        KeyPressMsg(key: 'up') => (CounterModel(count: count + 1), null),
        KeyPressMsg(key: 'down') => (CounterModel(count: count - 1), null),
        KeyPressMsg(key: 'q' || 'ctrl+c') => (this, () => quit()),
        _ => (this, null),
      };

  @override
  View view() => newView('Count: $count\\n\\n↑/↓ change it, q quits.');
}`;

const link =
  "font-medium text-mauve underline decoration-mauve/30 underline-offset-2 transition-colors hover:decoration-mauve";
const h2 = "text-balance text-2xl font-bold tracking-tight sm:text-3xl";
const lead = "mt-3 max-w-2xl text-lg leading-relaxed text-muted-foreground";

export default function HomePage() {
  const featured = getEntries("components")
    .filter((e) => e.featured)
    .slice(0, 6);

  return (
    <>
      {/* The first minute */}
      <section className="relative overflow-hidden">
        <div className="pointer-events-none absolute inset-0 bg-grid bg-grid-fade opacity-70" />
        <div className="container relative py-12 sm:py-16">
          <h1 className="max-w-3xl text-balance text-4xl font-bold tracking-tight sm:text-5xl">
            Build terminal programs in Dart
          </h1>
          <p className={lead}>
            A script that asks a few questions, a tool with commands, or an app
            that fills the screen.
          </p>

          <div className="mt-8 grid items-start gap-8 lg:grid-cols-[minmax(0,5fr)_minmax(0,6fr)]">
            <div className="min-w-0">
              <PreviewTabs
                label="Your shell"
                flush
                tabs={shells.map((s) => ({
                  id: s.id,
                  label: s.label,
                  copy: s.code,
                  content: (
                    <CodeBlock
                      code={s.code}
                      lang={s.id}
                      showChrome={false}
                      showCopy={false}
                      framed={false}
                    />
                  ),
                }))}
              />
              <ol className="mt-5 list-decimal space-y-2 pl-5 leading-relaxed text-muted-foreground">
                {steps.map((s) => (
                  <li key={s}>{s}</li>
                ))}
              </ol>
              <p className="mt-4 text-sm leading-relaxed text-muted-foreground">
                The second line lets the shell find dart_tui, in this window
                only.{" "}
                <Link
                  href="/guides/get-started#install-and-create"
                  className={link}
                >
                  How to keep it
                </Link>
              </p>
              <div className="mt-6 flex flex-wrap gap-3">
                <Link
                  href="/guides/get-started"
                  className="inline-flex h-11 items-center gap-2 rounded-lg bg-mauve px-5 font-medium text-white dark:text-[#11111b]"
                >
                  Get started
                  <ArrowRight className="h-4 w-4" aria-hidden="true" />
                </Link>
                <a
                  href={siteConfig.github}
                  target="_blank"
                  rel="noreferrer"
                  className="inline-flex h-11 items-center gap-2 rounded-lg border border-border bg-card px-5 font-medium transition-colors hover:border-mauve/40"
                >
                  <Github className="h-4 w-4" aria-hidden="true" />
                  GitHub
                </a>
              </div>
            </div>
            <TerminalFrame title="the first minute">
              <Image
                src="/gifs/start.gif"
                alt="Recording: dart_tui create makes a project, dart_tui dev runs it, and a change to its title shows at once while the ticked items stay ticked"
                width={1100}
                height={620}
                unoptimized
                priority
                className="h-auto w-full rounded-md"
              />
            </TerminalFrame>
          </div>
        </div>
      </section>

      {/* A real app */}
      <section className="border-t border-border/70">
        <div className="container grid items-center gap-8 py-14 lg:grid-cols-[minmax(0,6fr)_minmax(0,5fr)]">
          <TerminalFrame title="pubgrade" className="lg:order-first">
            <Image
              src="/gifs/pubgrade.gif"
              alt="Recording of pubgrade: a changelog, an upgrade that breaks a test, a rollback, and then the safe upgrades"
              width={960}
              height={540}
              unoptimized
              className="h-auto w-full rounded-md"
            />
          </TerminalFrame>
          <div className="order-first min-w-0 lg:order-last">
            <h2 className={h2}>A real app: pubgrade</h2>
            <p className={lead}>
              It upgrades the packages of a Dart or Flutter project. You read
              what changed, apply it and run your tests. If they fail, one key
              puts your files back.
            </p>
            <p className="mt-4 leading-relaxed text-muted-foreground">
              pubgrade is built with dart_tui and is part of its repository.{" "}
              <a
                href="https://pub.dev/packages/pubgrade"
                target="_blank"
                rel="noreferrer"
                className={link}
              >
                Install it from pub.dev
              </a>
              ,{" "}
              <a
                href={`${siteConfig.github}/tree/main/apps/pubgrade`}
                target="_blank"
                rel="noreferrer"
                className={link}
              >
                read the source
              </a>
              , or see{" "}
              <Link href="/made-with" className={link}>
                other projects
              </Link>
              .
            </p>
          </div>
        </div>
      </section>

      {/* Tasks */}
      <section className="border-t border-border/70">
        <div className="container py-14">
          <h2 className={h2}>What do you want to do?</h2>
          <ul className="mt-6 grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            {tasks.map(([label, href]) => (
              <li key={href}>
                <Link
                  href={href}
                  className="flex h-full items-center justify-between gap-3 rounded-lg border border-border bg-card p-4 font-medium transition-colors hover:border-mauve/40"
                >
                  {label}
                  <ArrowRight className="h-4 w-4 shrink-0 text-muted-foreground" aria-hidden="true" />
                </Link>
              </li>
            ))}
          </ul>
        </div>
      </section>

      {/* The code */}
      <section className="border-t border-border/70">
        <div className="container grid items-center gap-8 py-14 lg:grid-cols-[minmax(0,4fr)_minmax(0,7fr)]">
          <div className="min-w-0">
            <h2 className={h2}>A whole app in one file</h2>
            <p className={lead}>
              A model holds the state. <code className="font-mono">update</code>{" "}
              takes a message, such as a key press, and returns the next model.{" "}
              <code className="font-mono">view</code> returns the text to show.
            </p>
            <p className="mt-4 leading-relaxed text-muted-foreground">
              This is called the Elm architecture, after the language Elm. Bubble
              Tea, a terminal library for Go, works the same way.{" "}
              <Link href="/guides/mvu-architecture" className={link}>
                How it works
              </Link>
            </p>
          </div>
          <CodeBlock code={counter} lang="dart" className="min-w-0" />
        </div>
      </section>

      {/* Components */}
      <section className="border-t border-border/70">
        <div className="container py-14">
          <div className="flex flex-wrap items-end justify-between gap-4">
            <h2 className={h2}>Ready-made components</h2>
            <Link href="/components" className={link}>
              All components
            </Link>
          </div>
          <div className="mt-6 grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
            {featured.map((entry) => (
              <ComponentCard key={entry.slug} entry={entry} />
            ))}
          </div>
        </div>
      </section>

      {/* Fit */}
      <section className="border-t border-border/70">
        <div className="container py-14">
          <h2 className={h2}>Is it the right package for you?</h2>
          <div className="mt-6 grid gap-8 leading-relaxed text-muted-foreground lg:grid-cols-2">
            <ul className="list-disc space-y-2 pl-5">
              <li>
                If you think in Flutter widgets, or need the app in a browser,
                nocterm fits better.
              </li>
              <li>
                If you need only a few prompts and a spinner, mason_logger is
                smaller and far more used.
              </li>
              <li>
                If you want prompts, commands and full-screen apps from one
                package, or you like Bubble Tea, dart_tui is made for that.
              </li>
            </ul>
            <ul className="list-disc space-y-2 pl-5">
              <li>
                It is young: the first release was in March 2026. One person
                maintains it.
              </li>
              <li>
                CI tests it on Linux, macOS and Windows. Windows 10 is not
                tested.
              </li>
              <li>Real pictures were tested in Ghostty only.</li>
            </ul>
          </div>
          <p className="mt-6">
            <Link
              href="/guides/choosing-a-dart-terminal-package"
              className={link}
            >
              Compare seven Dart terminal packages
            </Link>
          </p>
        </div>
      </section>
    </>
  );
}
