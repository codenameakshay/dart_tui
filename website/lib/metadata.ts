import type { Metadata } from "next";
import { formatSocialTitle } from "./navigation.ts";
import { siteConfig } from "./utils.ts";

function socialMetadata(
  title: string,
  description: string,
  url?: string,
): Pick<Metadata, "openGraph" | "twitter"> {
  const socialTitle = formatSocialTitle(title, siteConfig.name);
  return {
    openGraph: {
      title: socialTitle,
      description,
      images: [
        {
          url: "/og.png",
          width: 1200,
          height: 630,
          alt: siteConfig.tagline,
        },
      ],
      ...(url ? { url } : {}),
      siteName: siteConfig.name,
      type: "website",
    },
    twitter: {
      card: "summary_large_image",
      title: socialTitle,
      description,
      images: [{ url: "/og.png", alt: siteConfig.tagline }],
    },
  };
}

/** Fallback metadata for the root layout without a page-specific URL. */
export function defaultSiteMetadata(
  title: string,
  description: string,
): Metadata {
  return {
    title,
    description,
    ...socialMetadata(title, description),
  };
}

/** Title, description, address and link preview of one page. */
export function pageMetadata(
  path: string,
  title: string,
  description: string,
): Metadata {
  return {
    title,
    description,
    alternates: { canonical: path },
    ...socialMetadata(title, description, path),
  };
}

/** Metadata for the 404 page, excluded from search indexing. */
export function notFoundMetadata(): Metadata {
  const title = "Page not found";
  const description = `This page is not on the ${siteConfig.name} site.`;
  return {
    title,
    description,
    robots: { index: false },
    ...socialMetadata(title, description),
  };
}
