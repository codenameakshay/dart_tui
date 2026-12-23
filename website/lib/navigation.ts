/** Pure navigation, tab, heading and title helpers shared by UI and tests. */

export function isActivePath(pathname: string, href: string): boolean {
  if (href === "/") return pathname === "/";
  return pathname === href || pathname.startsWith(`${href}/`);
}

export function isExactPath(pathname: string, href: string): boolean {
  return pathname === href;
}

export function resolveActiveTab<T extends { id: string }>(
  tabs: readonly T[],
  active: string | undefined,
): string | undefined {
  return tabs.some((t) => t.id === active) ? active : tabs[0]?.id;
}

export function nextTabIndex(
  current: number,
  total: number,
  key: string,
): number | null {
  if (total <= 0) return null;
  switch (key) {
    case "ArrowRight":
      return (current + 1) % total;
    case "ArrowLeft":
      return (current - 1 + total) % total;
    case "Home":
      return 0;
    case "End":
      return total - 1;
    default:
      return null;
  }
}

export function shouldUsePreviewTabs(
  hasGif: boolean,
  snippetCount: number,
): boolean {
  return hasGif && snippetCount > 0;
}

export function slugifyHeading(text: string): string {
  return text
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/(^-|-$)/g, "");
}

export function formatSocialTitle(title: string, siteName: string): string {
  return title.includes(siteName) ? title : `${title} | ${siteName}`;
}
