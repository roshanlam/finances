import { Loader2, Smartphone, X } from "lucide-react"
import QRCode from "qrcode"
import * as React from "react"

import { Button } from "@/components/ui/button"

interface PhoneState {
  on: boolean
  url: string
  /** The same link by this computer's name, which survives an address change. */
  nameUrl?: string
  /** The key is kept with the store, so the view comes back after a restart. */
  kept?: boolean
  away?: AwayState
}

/** The view away from home: a sealed copy on a relay (finances/away.py). */
interface AwayState {
  /** A relay is set, so it can be turned on. */
  available: boolean
  on: boolean
  url: string
  sentAt: string
  error: string
}

async function call(change?: { on: boolean } | { away: boolean }): Promise<PhoneState> {
  const res = await fetch("/api/phone", change === undefined ? undefined : {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(change),
  })
  const body = await res.json()
  if (!res.ok) throw new Error(body.error ?? `HTTP ${res.status}`)
  return body
}

/**
 * Look at the dashboard on a phone, over the home Wi-Fi.
 *
 * Off until asked for. On, it shows a code to scan: the link carries a key,
 * and the phone gets a read-only view it can add to its home screen. The view
 * stays on across restarts, so that icon keeps working on a computer that is
 * always on; turning it off forgets the key and ends every phone's access.
 */
export function PhoneShare() {
  const [open, setOpen] = React.useState(false)
  const [state, setState] = React.useState<PhoneState | null>(null)
  const [qr, setQr] = React.useState("")
  const [busy, setBusy] = React.useState(false)
  const [error, setError] = React.useState<string | null>(null)
  const [byName, setByName] = React.useState(false)
  const [where, setWhere] = React.useState<"home" | "away">("home")
  const away = state?.away
  const home = (byName && state?.nameUrl) || state?.url || ""
  const link = where === "away" ? (away?.url ?? "") : home

  React.useEffect(() => {
    if (open && !state) call().then(setState).catch((e: Error) => setError(e.message))
  }, [open, state])

  React.useEffect(() => {
    if (!link) return setQr("")
    QRCode.toDataURL(link, { margin: 1, width: 220 }).then(setQr).catch(() => setQr(""))
  }, [link])

  async function toggle() {
    setBusy(true)
    setError(null)
    try {
      setState(await call(where === "away" ? { away: !away?.on } : { on: !state?.on }))
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="relative" data-write>
      <Button
        variant="ghost"
        size="icon"
        className="size-8"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-label="Look at this on your phone"
        title="Look at this on your phone"
      >
        <Smartphone />
      </Button>
      {open && (
        <div
          role="dialog"
          aria-label="Phone view"
          className="glass absolute right-0 z-50 mt-2 w-72 rounded-[var(--radius-card)] p-4 text-sm"
        >
          <div className="flex items-start justify-between gap-2">
            <p className="font-medium">On your phone</p>
            <button
              type="button"
              onClick={() => setOpen(false)}
              aria-label="Close"
              className="text-[var(--color-ink-muted)] hover:text-[var(--color-ink)]"
            >
              <X className="size-4" />
            </button>
          </div>
          <div
            role="tablist"
            aria-label="Where the phone is"
            className="mt-3 grid grid-cols-2 gap-1 rounded-full bg-[var(--color-plane)] p-1 text-xs"
          >
            {(["home", "away"] as const).map((w) => (
              <button
                key={w}
                type="button"
                role="tab"
                aria-selected={where === w}
                onClick={() => {
                  setWhere(w)
                  setError(null)
                }}
                className={
                  where === w
                    ? "rounded-full bg-[var(--color-surface)] py-1 font-medium shadow-[var(--shadow-pill)]"
                    : "rounded-full py-1 text-[var(--color-ink-secondary)]"
                }
              >
                {w === "home" ? "At home" : "Away from home"}
              </button>
            ))}
          </div>
          {where === "home" &&
            (state?.on ? (
              <>
                <p className="mt-2 text-xs text-[var(--color-ink-secondary)]">
                  Scan this with your phone's camera, on the same Wi-Fi, then add the page
                  to your home screen to keep it as an app. It is read-only; anyone with the
                  code can see your numbers until you turn it off.
                </p>
                {qr && (
                  <img src={qr} alt="Code to scan with your phone" className="mx-auto mt-3 size-44 rounded" />
                )}
                <p className="mt-2 font-mono text-[10px] break-all text-[var(--color-ink-muted)]">
                  {link}
                </p>
                {state.nameUrl && (
                  <label className="mt-2 flex items-start gap-2 text-xs text-[var(--color-ink-secondary)]">
                    <input
                      type="checkbox"
                      checked={byName}
                      onChange={(e) => setByName(e.target.checked)}
                      className="mt-0.5 size-3.5 accent-[var(--color-accent)]"
                    />
                    <span>
                      Use this computer's name instead of its address. Better for an app you
                      keep: it survives the router handing out a new address.
                    </span>
                  </label>
                )}
                <p className="mt-2 text-xs text-[var(--color-ink-muted)]">
                  {state.kept
                    ? "Stays on after a restart. Turning it off signs out every phone."
                    : "On until the dashboard stops."}
                </p>
              </>
            ) : (
              <p className="mt-2 text-xs text-[var(--color-ink-secondary)]">
                See this dashboard on your phone or a partner's, read-only, over your home
                Wi-Fi, and keep it on the home screen like an app. Nothing goes through the
                internet. Use it only on a network you trust.
              </p>
            ))}
          {where === "away" &&
            (away?.on ? (
              <>
                <p className="mt-2 text-xs text-[var(--color-ink-secondary)]">
                  Scan this from anywhere. The phone gets an encrypted copy of these
                  numbers; the key is only in this code, so the server that holds the copy
                  cannot read it. Anyone with the code can, until you turn it off.
                </p>
                {qr && (
                  <img src={qr} alt="Code to scan with your phone" className="mx-auto mt-3 size-44 rounded" />
                )}
                <p className="mt-2 text-xs text-[var(--color-ink-muted)]">
                  {away.error
                    ? `The copy could not be sent: ${away.error}`
                    : `Copy sent ${away.sentAt ? new Date(away.sentAt).toLocaleString() : "just now"}. A new one goes out when the numbers change, while this dashboard is running.`}
                </p>
              </>
            ) : (
              <p className="mt-2 text-xs text-[var(--color-ink-secondary)]">
                {away?.available
                  ? "See these numbers on your phone from anywhere, with nothing to install. This computer encrypts a read-only copy and leaves it on a relay; only the code you scan can open it. This is the one thing that leaves this computer, and it leaves encrypted."
                  : "No relay is set up for this yet. Start finances with FINANCES_RELAY set to one (see finances relay)."}
              </p>
            ))}
          {error && <p className="mt-2 text-xs text-[var(--color-critical)]">{error}</p>}
          <Button
            size="sm"
            variant={(where === "away" ? away?.on : state?.on) ? "outline" : "default"}
            className="mt-3 w-full"
            onClick={() => void toggle()}
            disabled={busy || !state || (where === "away" && !away?.available && !away?.on)}
          >
            {busy && <Loader2 className="animate-spin" aria-hidden />}
            {(where === "away" ? away?.on : state?.on) ? "Turn off" : "Turn on"}
          </Button>
        </div>
      )}
    </div>
  )
}
