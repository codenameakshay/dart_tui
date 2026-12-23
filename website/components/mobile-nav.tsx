"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { SidebarNav } from "@/components/sidebar";
import { isActivePath, isExactPath } from "@/lib/navigation";
import { cn } from "@/lib/utils";

const links = [
  { href: "/guides", label: "Guides" },
  { href: "/components", label: "Components" },
  { href: "/blocks", label: "Blocks" },
  { href: "/examples", label: "Examples" },
  { href: "/made-with", label: "Made with dart_tui" },
  { href: "/changelog", label: "Changelog" },
];

export function MobileNav({ onNavigate }: { onNavigate?: () => void }) {
  const pathname = usePathname();

  return (
    <div id="mobile-nav" className="border-t border-border bg-background lg:hidden">
      <div className="container max-h-[70vh] overflow-y-auto py-6">
        <nav aria-label="Mobile navigation">
          <ul className="mb-6 flex flex-col gap-3 px-2 text-sm font-medium">
            {links.map((link) => {
              const active = isActivePath(pathname, link.href);
              const exact = isExactPath(pathname, link.href);
              return (
                <li key={link.href}>
                  <Link
                    href={link.href}
                    onClick={onNavigate}
                    aria-current={exact ? "page" : undefined}
                    className={cn(
                      "transition-colors",
                      active
                        ? "text-foreground"
                        : "text-muted-foreground hover:text-foreground",
                    )}
                  >
                    {link.label}
                  </Link>
                </li>
              );
            })}
          </ul>
        </nav>
        <SidebarNav onNavigate={onNavigate} label="Mobile documentation" />
      </div>
    </div>
  );
}
