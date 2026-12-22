import type { Metadata } from "next";
import { siteConfig } from "@/lib/utils";

/** Title, description, address and link preview of one page. */
export function pageMetadata(
  path: string,
  title: string,
  description: string,
): Metadata {
  const card = { title, description, images: ["/og.png"] };
  return {
    title,
    description,
    alternates: { canonical: path },
    openGraph: {
      ...card,
      images: [{ url: "/og.png", width: 1200, height: 630, alt: siteConfig.tagline }],
      url: path,
      siteName: siteConfig.name,
      type: "website",
    },
    twitter: { ...card, card: "summary_large_image" },
  };
}
