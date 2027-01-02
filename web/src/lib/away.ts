/**
 * The phone view away from home (finances/away.py).
 *
 * The computer leaves a sealed copy of the read-only view on a relay. The link
 * to it ends in `#away=<secret>`; a browser never sends that part anywhere.
 * From the secret this page works out where the copy is and the key that
 * opens it, fetches it, and decrypts it here. The relay only ever holds what
 * it cannot read.
 *
 * The secret is kept in this browser so the page still opens after the
 * address bar has been tidied, and until the computer turns the view off.
 */

import { installSnapshot } from "./demo"

const KEPT = "finances-away"
const NOT_HERE = "This is a read-only copy. Changes are made on the computer that sent it."

/** A relay marks the page it serves; the dashboard on your computer is not marked. */
export const ON_RELAY = (window as { FINANCES_AWAY?: number }).FINANCES_AWAY === 1

/** When the copy on screen was made, or "" when this is not the away view. */
export let awayAsOf = ""

function unb64(text: string): Uint8Array<ArrayBuffer> {
  const b = atob(text.replaceAll("-", "+").replaceAll("_", "/"))
  const out = new Uint8Array(new ArrayBuffer(b.length))
  for (let i = 0; i < b.length; i++) out[i] = b.charCodeAt(i)
  return out
}

function b64(raw: ArrayBuffer): string {
  return btoa(String.fromCharCode(...new Uint8Array(raw)))
    .replaceAll("+", "-")
    .replaceAll("/", "_")
    .replace(/=+$/, "")
}

/** The secret from the link, or the one kept from an earlier visit. */
export function awaySecret(): string {
  const m = /^#away=([A-Za-z0-9_-]{43})$/.exec(window.location.hash)
  if (m) {
    try {
      window.localStorage.setItem(KEPT, m[1])
    } catch {
      // Private browsing: it works for this visit.
    }
    window.history.replaceState(null, "", window.location.pathname)
    return m[1]
  }
  if (!ON_RELAY) return ""
  try {
    return window.localStorage.getItem(KEPT) ?? ""
  } catch {
    return ""
  }
}

async function part(secret: CryptoKey, info: string, bytes: number): Promise<ArrayBuffer> {
  return crypto.subtle.deriveBits(
    {
      name: "HKDF",
      hash: "SHA-256",
      salt: new Uint8Array(0),
      info: new TextEncoder().encode(`finances away ${info}`),
    },
    secret,
    bytes * 8,
  )
}

/** Fetch the copy, open it, and answer the app from it. Throws with words for a person. */
export async function openAway(secret: string): Promise<void> {
  if (!window.crypto?.subtle || typeof DecompressionStream === "undefined")
    throw new Error("This browser is too old to open the copy. Update it and scan the code again.")
  const raw = await crypto.subtle.importKey("raw", unb64(secret), "HKDF", false, ["deriveBits"])
  const id = b64(await part(raw, "id", 16))
  const key = await crypto.subtle.importKey("raw", await part(raw, "key", 32), "AES-GCM", false, [
    "decrypt",
  ])

  let res: Response
  try {
    res = await fetch(`/b/${id}`, { cache: "no-store" })
  } catch {
    throw new Error("No connection. Try again when you are online.")
  }
  if (res.status === 404) {
    try {
      window.localStorage.removeItem(KEPT)
    } catch {
      // nothing kept
    }
    throw new Error(
      "This link no longer works. It was turned off on the computer; scan the new code there.",
    )
  }
  if (!res.ok) throw new Error(`The copy could not be fetched (${res.status}). Try again later.`)

  const blob = new Uint8Array(await res.arrayBuffer())
  let packed: ArrayBuffer
  try {
    packed = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: blob.slice(0, 12) },
      key,
      blob.slice(12),
    )
  } catch {
    throw new Error("The copy could not be opened with this link. Scan the code again.")
  }
  const text = await new Response(
    new Blob([packed]).stream().pipeThrough(new DecompressionStream("deflate-raw")),
  ).text()
  const { asOf, files } = JSON.parse(text) as { asOf: string; files: Record<string, unknown> }
  awayAsOf = asOf
  installSnapshot(async (file) => files[file], { readOnly: true, away: true, asOf }, NOT_HERE)
}

/** Stop keeping the secret in this browser. */
export function forgetAway(): void {
  try {
    window.localStorage.removeItem(KEPT)
  } catch {
    // nothing kept
  }
}
