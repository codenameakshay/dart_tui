import Link from "next/link";
import { Logo } from "@/components/logo";
import { guideGroups } from "@/content";
import { siteConfig } from "@/lib/utils";

const columns = [
  ...guideGroups.slice(0, 2).map((g) => ({
    title: g.title,
    links: g.items.map((e) => ({ label: e.name, href: `/guides/${e.slug}` })),
  })),
  {
    title: "Browse",
    links: [
      { label: "Components", href: "/components" },
      { label: "Blocks", href: "/blocks" },
      { label: "Examples", href: "/examples" },
      { label: "All guides", href: "/guides" },
      { label: "Made with dart_tui", href: "/made-with" },
      { label: "Changelog", href: "/changelog" },
    ],
  },
  {
    title: "Project",
    links: [
      { label: "GitHub", href: siteConfig.github },
      { label: "pub.dev", href: siteConfig.pub },
      {
        label: "API reference",
        href: "https://pub.dev/documentation/dart_tui/latest/",
      },
      { label: "Report a problem", href: `${siteConfig.github}/issues` },
      { label: "Bubble Tea", href: "https://github.com/charmbracelet/bubbletea" },
      { label: "Lipgloss", href: "https://github.com/charmbracelet/lipgloss" },
    ],
  },
];

export function SiteFooter() {
  return (
    <footer className="border-t border-border/70">
      <div className="container py-14">
        <div className="grid grid-cols-2 gap-10 lg:grid-cols-[1.4fr_repeat(4,1fr)]">
          <div className="col-span-2 max-w-xs lg:col-span-1">
            <Logo />
            <p className="mt-4 text-sm leading-relaxed text-muted-foreground">
              {siteConfig.tagline}. The architecture follows Bubble Tea, and the
              styling follows Lipgloss.
            </p>
          </div>
          {columns.map((col) => (
            <div key={col.title}>
              <p className="mb-3 font-mono text-xs font-semibold uppercase tracking-wider text-muted-foreground">
                {col.title}
              </p>
              <ul className="flex flex-col gap-2 text-sm">
                {col.links.map((link) => (
                  <li key={link.label}>
                    {link.href.startsWith("https://") ? (
                      <a
                        href={link.href}
                        target="_blank"
                        rel="noreferrer"
                        className="text-muted-foreground transition-colors hover:text-foreground"
                      >
                        {link.label}
                      </a>
                    ) : (
                      <Link
                        href={link.href}
                        className="text-muted-foreground transition-colors hover:text-foreground"
                      >
                        {link.label}
                      </Link>
                    )}
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>

        <div className="mt-12 flex flex-col items-center justify-between gap-3 border-t border-border/70 pt-6 text-xs text-muted-foreground sm:flex-row">
          <p>
            Released under the MIT License. © {new Date().getFullYear()}{" "}
            dart_tui.
          </p>
          <p className="font-mono">
            v{siteConfig.version} · built with Next.js on Vercel
          </p>
        </div>
      </div>
    </footer>
  );
}
