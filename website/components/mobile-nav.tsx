"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { SidebarNav } from "@/components/sidebar";
import { cn } from "@/lib/utils";

const links = [
  { href: "/guides", label: "All guides" },
  { href: "/made-with", label: "Made with dart_tui" },
  { href: "/changelog", label: "Changelog" },
];

export function MobileNav({ onNavigate }: { onNavigate?: () => void }) {
  const pathname = usePathname();

  return (
    <div className="border-t border-border bg-background lg:hidden">
      <div className="container max-h-[70vh] overflow-y-auto py-6">
        <ul className="mb-6 flex flex-col gap-3 px-2 text-sm font-medium">
          {links.map((link) => (
            <li key={link.href}>
              <Link
                href={link.href}
                onClick={onNavigate}
                aria-current={pathname === link.href ? "page" : undefined}
                className={cn(
                  "transition-colors",
                  pathname === link.href
                    ? "text-foreground"
                    : "text-muted-foreground hover:text-foreground",
                )}
              >
                {link.label}
              </Link>
            </li>
          ))}
        </ul>
        <SidebarNav onNavigate={onNavigate} />
      </div>
    </div>
  );
}
