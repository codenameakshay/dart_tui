import { clsx, type ClassValue } from "clsx";
import { twMerge } from "tailwind-merge";

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}

export const siteConfig = {
  name: "dart_tui",
  tagline: "Build terminal programs in Dart",
  description:
    "Write a script that asks a few questions, a tool with commands, or an app that fills the screen. Make a project in a minute, and change it while it runs.",
  url: "https://dart-tui.vercel.app",
  github: "https://github.com/codenameakshay/dart_tui",
  pub: "https://pub.dev/packages/dart_tui",
  version: "3.7.0",
};
