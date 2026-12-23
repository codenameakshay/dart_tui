import { CategoryIndex } from "@/components/category-index";
import { CATEGORY_META } from "@/content";
import { pageMetadata } from "@/lib/metadata";

export const metadata = pageMetadata(
  "/guides",
  CATEGORY_META.guides.title,
  CATEGORY_META.guides.blurb,
);

export default function GuidesPage() {
  return <CategoryIndex category="guides" />;
}
