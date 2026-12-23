import { CategoryIndex } from "@/components/category-index";
import { CATEGORY_META } from "@/content";
import { pageMetadata } from "@/lib/metadata";

export const metadata = pageMetadata(
  "/blocks",
  CATEGORY_META.blocks.title,
  CATEGORY_META.blocks.blurb,
);

export default function BlocksPage() {
  return <CategoryIndex category="blocks" />;
}
