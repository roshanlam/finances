/**
 * The finances relay on Cloudflare Workers: where the sealed copy for the
 * phone view waits. The same rules as finances/relay.py, which is the one to
 * read first and the one to run if you would rather host your own.
 *
 *   PUT    /b/<id>   Authorization: Bearer <write>   store or replace the copy
 *   GET    /b/<id>                                   the copy, to anyone who knows the id
 *   DELETE /b/<id>   Authorization: Bearer <write>   forget it
 *   anything else                                    the viewer (static files beside this)
 *
 * A copy is sealed on the sender's computer; the key is in the link after the
 * "#", which never reaches this code. Nothing here can read a copy. The first
 * PUT to an id decides its write token, and only its SHA-256 is kept.
 */

const ID = /^\/b\/([A-Za-z0-9_-]{16,64})$/
const MAX_BYTES = 8 * 1024 * 1024
// A copy nobody has replaced for this long is dropped by the store itself.
const KEEP_SECONDS = 90 * 86400

const HEADERS = {
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Cache-Control": "no-store",
}

const reply = (status, body = null, extra = {}) =>
  new Response(body, { status, headers: { ...HEADERS, ...extra } })

async function sha256(text) {
  const raw = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text))
  return [...new Uint8Array(raw)].map((b) => b.toString(16).padStart(2, "0")).join("")
}

/** Same length always, so comparing tells nothing by how long it takes. */
function same(a, b) {
  if (a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}

async function mayWrite(request, held) {
  const token = (request.headers.get("Authorization") ?? "").replace(/^Bearer /, "").trim()
  if (token.length < 16) return null
  const digest = await sha256(token)
  if (held && !same(held, digest)) return null
  return digest
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url)
    const m = ID.exec(url.pathname)
    if (!m) {
      if (url.pathname.startsWith("/b/") || url.pathname.startsWith("/api/")) return reply(404)
      return env.ASSETS.fetch(request)
    }
    const name = `b/${m[1]}`

    if (request.method === "GET" || request.method === "HEAD") {
      const found = await env.COPIES.get(name, { type: "arrayBuffer" })
      if (!found) return reply(404)
      return reply(200, request.method === "HEAD" ? null : found, {
        "Content-Type": "application/octet-stream",
        "Content-Length": String(found.byteLength),
      })
    }

    if (request.method !== "PUT" && request.method !== "DELETE") return reply(405)

    // Writes are what a stranger could flood: a few a minute is plenty for one computer.
    if (env.WRITES) {
      const who = request.headers.get("CF-Connecting-IP") ?? "unknown"
      const { success } = await env.WRITES.limit({ key: who })
      if (!success) return reply(429)
    }

    const { value: head, metadata } = await env.COPIES.getWithMetadata(name, { type: "stream" })
    await head?.cancel()
    const held = metadata?.write ?? ""

    if (request.method === "DELETE") {
      if (!head) return reply(404)
      if (!(await mayWrite(request, held))) return reply(403)
      await env.COPIES.delete(name)
      return reply(204)
    }

    const length = Number(request.headers.get("Content-Length") ?? NaN)
    if (!Number.isInteger(length)) return reply(411)
    if (length < 28 || length > MAX_BYTES) return reply(413)
    const digest = await mayWrite(request, held)
    if (!digest) return reply(403)
    const body = await request.arrayBuffer()
    if (body.byteLength < 28 || body.byteLength > MAX_BYTES) return reply(413)
    await env.COPIES.put(name, body, { metadata: { write: digest }, expirationTtl: KEEP_SECONDS })
    return reply(204)
  },
}
