import { clsx, type ClassValue } from "clsx";
import { twMerge } from "tailwind-merge";

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}

export const siteConfig = {
  name: "dart_tui",
  tagline: "Elm-style terminal UI framework for Dart",
  description:
    "Build command-line tools and full-screen terminal apps in pure Dart, with a Model–Update–View architecture, 28 ready-made components, and styling in the manner of Lipgloss.",
  url: "https://dart-tui.vercel.app",
  github: "https://github.com/codenameakshay/dart_tui",
  pub: "https://pub.dev/packages/dart_tui",
  version: "3.6.0",
};
