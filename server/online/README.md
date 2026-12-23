# Online codes server

Gives a room a 5-letter code and passes packets between players. Runs on Cloudflare's free plan. It stores nothing.

Deploy (needs Node.js and a free Cloudflare account), from this folder:

    npx wrangler login
    npx wrangler deploy

Deploy prints an address like `https://party-apers-online.NAME.workers.dev`.
Put it in `scenes/main.tscn`, node Main, property `Online Url`, starting with `wss://` instead of `https://`.

If the packet format changes, raise PROTOCOL in `src/worker.js` and `scripts/net/online_peer.gd` together.
