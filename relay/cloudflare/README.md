# The public relay, on Cloudflare

Where the sealed copy for the phone view waits when the phone is away from
home. It is `finances/relay.py` again, as a Cloudflare Worker with a KV
namespace: the same four routes and the same rules. It cannot read a copy; the
key is in the link, after the `#`.

```bash
./build.sh                       # the page it serves, into site/
npx wrangler dev                 # run it on this computer
npx wrangler kv namespace create finances-relay-copies   # its id goes in wrangler.jsonc
npx wrangler deploy
```

`wrangler.jsonc` names the address it answers on. Copies not replaced for 90
days expire by themselves, and writes are limited per address. KV takes up to
a minute to forget a deleted copy everywhere.
To run your own somewhere else, `finances relay` is the plain version.
