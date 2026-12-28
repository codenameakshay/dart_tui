export interface Project {
  name: string;
  /** One fact about what it does. No praise, no versions, no numbers. */
  what: string;
  links: { label: string; href: string }[];
  /** Part of the dart_tui repository. */
  own?: boolean;
  gif?: string;
}

export const projects: Project[] = [
  {
    name: "pubgrade",
    what: "Upgrades the packages of a Dart or Flutter project: read what changed, apply it, run the tests, and roll back when they fail.",
    links: [
      { label: "pub.dev", href: "https://pub.dev/packages/pubgrade" },
      {
        label: "Source",
        href: "https://github.com/codenameakshay/dart_tui/tree/main/apps/pubgrade",
      },
    ],
    own: true,
    gif: "pubgrade.gif",
  },
  {
    name: "co_arc",
    what: "Lists, registers and manages self-hosted GitHub Actions runners from the terminal.",
    links: [
      { label: "pub.dev", href: "https://pub.dev/packages/co_arc" },
      {
        label: "Source",
        href: "https://github.com/coco-de/co-package/tree/main/packages/co_arc",
      },
    ],
  },
  {
    name: "flutter_agent_harness",
    what: "A package for AI agents in Dart and Flutter. Its coding agent for the terminal, `fa`, uses dart_tui.",
    links: [
      {
        label: "pub.dev",
        href: "https://pub.dev/packages/flutter_agent_harness",
      },
      {
        label: "Source",
        href: "https://github.com/IstiN/flutter_agent_harness",
      },
    ],
  },
];
