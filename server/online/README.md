# Online codes server

Gives a room a 5-letter code and passes packets between players. Runs on Cloudflare's free plan. The only thing it stores is which player id has which badge.

Deploy (needs Node.js and a free Cloudflare account), from this folder:

    npx wrangler login
    npx wrangler deploy

Deploy prints an address like `https://party-apers-online.NAME.workers.dev`.
Put it in `scenes/main.tscn`, node Main, property `Online Url`, starting with `wss://` instead of `https://`.

## Badges

Every device makes a secret key the first time the game runs and keeps it in `user://player.cfg`. The player id is the
hash of that key, and the NAME page of the lobby computer shows it. `OWNER_IDS` in `wrangler.jsonc` lists the ids that
get the owner badge and the admin panel. A new device (for example a headset build) has its own id: add it there and deploy again.

If the packet format changes, raise PROTOCOL in `src/worker.js` and `scripts/net/online_peer.gd` together.
