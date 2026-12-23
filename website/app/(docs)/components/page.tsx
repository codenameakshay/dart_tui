import { CategoryIndex } from "@/components/category-index";
import { CATEGORY_META } from "@/content";
import { pageMetadata } from "@/lib/metadata";

export const metadata = pageMetadata(
  "/components",
  CATEGORY_META.components.title,
  CATEGORY_META.components.blurb,
);

export default function ComponentsPage() {
  return <CategoryIndex category="components" />;
}
