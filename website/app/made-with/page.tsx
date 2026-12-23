import Image from "next/image";
import { InlineMarkdown } from "@/components/markdown";
import { TerminalFrame } from "@/components/terminal-frame";
import { projects } from "@/content/made-with";
import { pageMetadata } from "@/lib/metadata";
import { siteConfig } from "@/lib/utils";

const description =
  "Public projects that use dart_tui, and how to add, change or remove one.";

export const metadata = {
  ...pageMetadata("/made-with", "Made with dart_tui", description),
  title: { absolute: "Made with dart_tui" },
};

const link =
  "font-medium text-mauve underline decoration-mauve/30 underline-offset-2 transition-colors hover:decoration-mauve";
const issue = `${siteConfig.github}/issues/new?template=made-with.yml`;

export default function MadeWithPage() {
  return (
    <div className="container py-10">
      <div className="mx-auto max-w-3xl">
        <h1 className="text-3xl font-bold tracking-tight sm:text-4xl">
          Made with dart_tui
        </h1>
        <p className="mt-3 text-lg leading-relaxed text-muted-foreground">
          These public projects use dart_tui. They come from a search
          on pub.dev for packages that depend on it, and from people who ask to
          be listed. An entry says what a project does. It is not a
          recommendation.
        </p>
        <p className="mt-3 leading-relaxed text-muted-foreground">
          Do you want an entry added, changed or removed?{" "}
          <a href={issue} target="_blank" rel="noreferrer" className={link}>
            Open an issue with this form
          </a>
          .
        </p>
        <ul className="mt-10 flex flex-col gap-5">
          {projects.map((p) => (
            <li
              key={p.name}
              className="rounded-xl border border-border bg-card p-5"
            >
              <h2 className="break-words text-xl font-semibold tracking-tight">
                {p.name}
              </h2>
              <p className="mt-2 leading-relaxed text-muted-foreground">
                <InlineMarkdown text={p.what} />
                {p.own && " It is part of the dart_tui repository."}
              </p>
              <p className="mt-3 flex gap-4 text-sm">
                {p.links.map((l) => (
                  <a
                    key={l.href}
                    href={l.href}
                    target="_blank"
                    rel="noreferrer"
                    aria-label={`${p.name}: ${l.label}`}
                    className={link}
                  >
                    {l.label}
                  </a>
                ))}
              </p>
              {p.gif && (
                <TerminalFrame title={p.name} className="mt-5">
                  <Image
                    src={`/gifs/${p.gif}`}
                    alt={`Recording of ${p.name} in a terminal`}
                    width={960}
                    height={540}
                    unoptimized
                    className="h-auto w-full rounded-md"
                  />
                </TerminalFrame>
              )}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
