# Security

## The design

- Statements, exports and the SQLite store stay on your machine. A fresh
  install makes no network request. Four features reach out, each only after
  you turn it on: Away from home (an encrypted copy to a relay), Ask with a
  Claude or OpenAI key, the SimpleFIN live feed, and `finances mcp` used with a
  cloud assistant. The README's
  [Privacy](https://github.com/roshanlam/finances#privacy) section lists what
  each one sends and where. `ask`, `enrich` and `parse --llm` talk to a model
  server on your computer unless you point `--endpoint` elsewhere.
- Away from home encrypts on your computer (AES-256-GCM, with keys derived by
  HKDF-SHA256 from a random 32-byte secret). The secret travels only in the
  link's `#` fragment, which browsers never send to a server. The relay stores
  a random ID, a SHA-256 of the write token and the encrypted copy; the first
  writer's token is the only one that can replace or delete it, and a copy not
  replaced for 90 days is dropped. The relay can see IP addresses, timing and
  size, never the contents.
- The phone view at home listens on the computer's private address over plain
  HTTP, behind a random key in its link, and answers reads only. Anyone on the
  same network could watch that traffic, so it is meant for a home network.
- `finances web` binds to 127.0.0.1 and sends no CORS headers. Requests whose
  `Host` or `Origin` is not localhost are refused (403), which blocks other
  websites in the same browser and DNS-rebinding attacks.
- Writes (budgets, goals, subscription marks) require an `application/json`
  body, which a cross-site form cannot send without a preflight this server
  never answers.
- `finances ask` runs model-written SQL on a read-only connection behind a
  SQLite authorizer that allows only SELECT.
- The Docker image publishes its port on 127.0.0.1 only, and `.dockerignore`
  is a whitelist, so personal files never reach the build context.

## Reporting a problem

Please do not open a public issue for a vulnerability. Use GitHub's
[private vulnerability reporting](https://github.com/roshanlam/finances/security/advisories/new)
for this repository. Never attach real statements; reproduce with
`finances demo` data or a redacted file.
