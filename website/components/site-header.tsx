"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Github, Search, Menu, X } from "lucide-react";
import { Logo } from "@/components/logo";
import { ThemeToggle } from "@/components/theme-toggle";
import { openCommandMenu } from "@/components/command-menu";
import { MobileNav } from "@/components/mobile-nav";
import { isActivePath, isExactPath } from "@/lib/navigation";
import { siteConfig, cn } from "@/lib/utils";

const nav = [
  { href: "/guides", label: "Guides" },
  { href: "/components", label: "Components" },
  { href: "/blocks", label: "Blocks" },
  { href: "/examples", label: "Examples" },
  { href: "/made-with", label: "Made with" },
  { href: "/changelog", label: "Changelog" },
];

export function SiteHeader() {
  const pathname = usePathname();
  const [mobileOpen, setMobileOpen] = useState(false);

  const headerRef = useRef<HTMLElement>(null);
  const menuButton = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    setMobileOpen(false);
  }, [pathname]);

  useEffect(() => {
    if (!mobileOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key.toLowerCase() === "k" && (e.metaKey || e.ctrlKey)) {
        setMobileOpen(false);
        return;
      }
      if (e.key !== "Escape") return;
      if (e.defaultPrevented || document.querySelector('[role="dialog"]')) {
        return;
      }
      const focusInHeader = headerRef.current?.contains(document.activeElement);
      setMobileOpen(false);
      if (focusInHeader) {
        menuButton.current?.focus();
      }
    };
    const onOpenCommandMenu = () => setMobileOpen(false);
    const media = window.matchMedia("(min-width: 1024px)");
    const onMediaChange = (e: MediaQueryListEvent) => {
      if (e.matches) setMobileOpen(false);
    };
    if (media.matches) {
      setMobileOpen(false);
    }
    document.addEventListener("keydown", onKey);
    window.addEventListener("open-command-menu", onOpenCommandMenu);
    media.addEventListener("change", onMediaChange);
    return () => {
      document.removeEventListener("keydown", onKey);
      window.removeEventListener("open-command-menu", onOpenCommandMenu);
      media.removeEventListener("change", onMediaChange);
    };
  }, [mobileOpen]);

  return (
    <header
      ref={headerRef}
      className="sticky top-0 z-50 w-full border-b border-border/70 glass"
    >
      <div className="container flex h-16 items-center gap-4">
        <Link href="/" className="flex items-center" aria-label="dart_tui home">
          <Logo />
        </Link>

        <nav aria-label="Main" className="ml-4 hidden items-center gap-1 lg:flex">
          {nav.map((item) => {
            const active = isActivePath(pathname, item.href);
            const exact = isExactPath(pathname, item.href);
            return (
              <Link
                key={item.label}
                aria-current={exact ? "page" : undefined}
                href={item.href}
                className={cn(
                  "whitespace-nowrap rounded-md px-2 py-1.5 lg:px-3 text-sm font-medium transition-colors",
                  active
                    ? "text-foreground"
                    : "text-muted-foreground hover:text-foreground",
                )}
              >
                {item.label}
              </Link>
            );
          })}
        </nav>

        <div className="ml-auto flex items-center gap-2">
          <button
            type="button"
            onClick={openCommandMenu}
            aria-label="Search documentation"
            className="group hidden h-9 items-center gap-2 rounded-md border border-border bg-card px-3 text-sm text-muted-foreground transition-colors hover:border-mauve/40 sm:flex"
          >
            <Search className="h-4 w-4" aria-hidden="true" />
            <span className="hidden lg:inline">Search…</span>
            <kbd
              aria-hidden="true"
              className="ml-2 hidden rounded border border-border bg-muted px-1.5 py-0.5 font-mono text-[10px] lg:inline"
            >
              ⌘K
            </kbd>
          </button>

          <button
            type="button"
            onClick={openCommandMenu}
            aria-label="Search documentation"
            className="inline-flex h-9 w-9 items-center justify-center rounded-md border border-border bg-card text-muted-foreground transition-colors hover:text-foreground sm:hidden"
          >
            <Search className="h-[1.05rem] w-[1.05rem]" aria-hidden="true" />
          </button>

          <a
            href={siteConfig.github}
            target="_blank"
            rel="noreferrer"
            aria-label="GitHub"
            className="inline-flex h-9 w-9 items-center justify-center rounded-md border border-border bg-card text-muted-foreground transition-colors hover:text-foreground"
          >
            <Github className="h-[1.05rem] w-[1.05rem]" aria-hidden="true" />
          </a>

          <ThemeToggle />

          <button
            ref={menuButton}
            type="button"
            aria-label="Menu"
            aria-controls="mobile-nav"
            aria-expanded={mobileOpen}
            onClick={() => setMobileOpen((o) => !o)}
            className="inline-flex h-9 w-9 items-center justify-center rounded-md border border-border bg-card text-muted-foreground transition-colors hover:text-foreground lg:hidden"
          >
            {mobileOpen ? (
              <X className="h-[1.05rem] w-[1.05rem]" aria-hidden="true" />
            ) : (
              <Menu className="h-[1.05rem] w-[1.05rem]" aria-hidden="true" />
            )}
          </button>
        </div>
      </div>

      {mobileOpen && <MobileNav onNavigate={() => setMobileOpen(false)} />}
    </header>
  );
}
