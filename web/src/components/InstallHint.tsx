import { awayAsOf } from "@/lib/away"
import { Share, SquarePlus, X } from "lucide-react"
import * as React from "react"

const KEY = "finances-install-hint"

function standalone(): boolean {
  return (
    window.matchMedia("(display-mode: standalone)").matches ||
    // Safari on iOS says so in its own way.
    (navigator as Navigator & { standalone?: boolean }).standalone === true
  )
}

/**
 * On a phone, in the browser: how to put this on the home screen.
 *
 * Shown on the read-only phone view only, until dismissed. From the home
 * screen it opens full-screen, like an app, on the link this phone was given;
 * it keeps working until the phone view is turned off on the computer.
 */
export function InstallHint() {
  const [show, setShow] = React.useState(false)

  React.useEffect(() => {
    let dismissed = false
    try {
      dismissed = localStorage.getItem(KEY) === "1"
    } catch {
      /* private mode: show it */
    }
    setShow(!dismissed && !standalone())
  }, [])

  if (!show) return null
  const ios = /iPhone|iPad|iPod/.test(navigator.userAgent)

  return (
    <aside
      aria-label="Add to your home screen"
      className="card mb-4 flex items-start gap-3.5 p-4 lg:hidden"
    >
      <span className="tile" aria-hidden>
        <SquarePlus className="size-5" strokeWidth={1.6} />
      </span>
      <div className="min-w-0 flex-1">
        <p className="font-semibold tracking-[-0.01em]">Keep it on your home screen</p>
        <p className="mt-0.5 text-sm leading-relaxed text-[var(--color-ink-secondary)]">
          {ios ? (
            <>
              Tap <Share className="mx-0.5 inline size-4 align-[-3px]" aria-label="Share" />, then{" "}
              <b className="font-semibold">Add to Home Screen</b>.
            </>
          ) : (
            <>
              Open the browser menu, then <b className="font-semibold">Add to Home screen</b>.
            </>
          )}{" "}
          It opens like an app, read-only, {awayAsOf ? "wherever you are" : "whenever this phone is on your home Wi-Fi"}.
        </p>
      </div>
      <button
        type="button"
        aria-label="Dismiss"
        onClick={() => {
          setShow(false)
          try {
            localStorage.setItem(KEY, "1")
          } catch {
            /* nothing to remember it in */
          }
        }}
        className="grid size-9 shrink-0 place-items-center rounded-full text-[var(--color-ink-muted)] hover:bg-[var(--color-plane)]"
      >
        <X className="size-4" />
      </button>
    </aside>
  )
}
