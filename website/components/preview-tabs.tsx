"use client";

import { useId, useRef, useState, type ReactNode } from "react";
import { CopyButton } from "@/components/copy-button";
import { nextTabIndex, resolveActiveTab } from "@/lib/navigation";
import { cn } from "@/lib/utils";

export interface PreviewTab {
  id: string;
  label: string;
  content: ReactNode;
  copy?: string;
}

/**
 * Preview/Code tab switcher. Tab contents are rendered on the server (the GIF
 * frame and shiki-highlighted code) and handed in as ReactNodes; this client
 * shell only toggles which one is visible.
 */
export function PreviewTabs({
  tabs,
  label = "Show the recording or the code",
  flush = false,
}: {
  tabs: PreviewTab[];
  /** What the tabs are for, for screen readers. */
  label?: string;
  flush?: boolean;
}) {
  const baseId = useId();
  const [active, setActive] = useState(tabs[0]?.id);
  const tabRefs = useRef<(HTMLButtonElement | null)[]>([]);

  if (tabs.length === 0) return null;

  const currentId = resolveActiveTab(tabs, active);
  const currentTab = tabs.find((t) => t.id === currentId);

  return (
    <div className="overflow-hidden rounded-xl border border-border bg-card">
      <div className="flex items-center justify-between gap-2 border-b border-border bg-muted/40 px-2">
        <div
          role="tablist"
          aria-label={label}
          className="flex min-w-0 items-center gap-1 overflow-x-auto overflow-y-hidden"
        >
          {tabs.map((tab, index) => {
            const isActive = currentId === tab.id;
            return (
              <button
                key={tab.id}
                ref={(el) => {
                  tabRefs.current[index] = el;
                }}
                type="button"
                role="tab"
                id={`${baseId}-tab-${tab.id}`}
                aria-selected={isActive}
                aria-controls={`${baseId}-panel-${tab.id}`}
                tabIndex={isActive ? 0 : -1}
                onClick={() => setActive(tab.id)}
                onKeyDown={(e) => {
                  const nextIndex = nextTabIndex(index, tabs.length, e.key);
                  if (nextIndex === null) return;
                  e.preventDefault();
                  setActive(tabs[nextIndex].id);
                  tabRefs.current[nextIndex]?.focus();
                }}
                className={cn(
                  "relative shrink-0 px-3 py-2.5 text-sm font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                  isActive
                    ? "text-foreground"
                    : "text-muted-foreground hover:text-foreground",
                )}
              >
                {tab.label}
                {isActive && (
                  <span className="absolute inset-x-2 bottom-0 h-0.5 rounded-full bg-mauve" />
                )}
              </button>
            );
          })}
        </div>
        {currentTab?.copy ? (
          <CopyButton
            key={currentId}
            value={currentTab.copy}
            className="shrink-0"
          />
        ) : null}
      </div>
      <div className={flush ? undefined : "p-4 sm:p-5"}>
        {tabs.map((tab) => {
          const isActive = currentId === tab.id;
          return (
            <div
              key={tab.id}
              role="tabpanel"
              id={`${baseId}-panel-${tab.id}`}
              aria-labelledby={`${baseId}-tab-${tab.id}`}
              hidden={!isActive}
              className={isActive ? "block" : "hidden"}
            >
              {tab.content}
            </div>
          );
        })}
      </div>
    </div>
  );
}
