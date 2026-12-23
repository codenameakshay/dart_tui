"use client";

import { Check, Copy } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/utils";

export function CopyButton({
  value,
  label = "Copy code",
  className,
}: {
  value: string;
  label?: string;
  className?: string;
}) {
  const [copied, setCopied] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const mounted = useRef(true);

  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
      if (timer.current !== null) {
        clearTimeout(timer.current);
      }
    };
  }, []);

  const handleCopy = () => {
    const clipboard = navigator.clipboard;
    if (!clipboard?.writeText) return;
    clipboard
      .writeText(value)
      .then(() => {
        if (!mounted.current) return;
        setCopied(true);
        if (timer.current !== null) {
          clearTimeout(timer.current);
        }
        timer.current = setTimeout(() => {
          setCopied(false);
          timer.current = null;
        }, 1600);
      })
      .catch(() => {});
  };

  return (
    <>
      <button
        type="button"
        aria-label={label}
        onClick={handleCopy}
        className={cn(
          "inline-flex h-7 w-7 items-center justify-center rounded-md border border-border bg-background/60 text-muted-foreground transition-colors hover:text-foreground",
          className,
        )}
      >
        {copied ? (
          <Check className="h-3.5 w-3.5 text-green" aria-hidden="true" />
        ) : (
          <Copy className="h-3.5 w-3.5" aria-hidden="true" />
        )}
      </button>
      <span className="sr-only" role="status">
        {copied ? "Copied" : ""}
      </span>
    </>
  );
}
