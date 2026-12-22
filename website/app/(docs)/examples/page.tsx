import { CategoryIndex } from "@/components/category-index";
import { CATEGORY_META } from "@/content";
import { pageMetadata } from "@/lib/metadata";

export const metadata = pageMetadata(
  "/examples",
  CATEGORY_META.examples.title,
  CATEGORY_META.examples.blurb,
);

export default function ExamplesPage() {
  return <CategoryIndex category="examples" />;
}
