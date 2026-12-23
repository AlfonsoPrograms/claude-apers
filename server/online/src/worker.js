// Party Apers online codes. Runs on Cloudflare Workers (free plan).
// Hands out a 5-letter code per room and passes packets between the host and the clients.
// Nothing is stored or logged. scripts/net/online_peer.gd is the game side.
//
// Packets inside a binary message, back to back, little endian:
//   int32 peer (target from the host, sender towards everyone else), uint8 mode and channel, uint32 length, data
import { DurableObject } from "cloudflare:workers";

const PROTOCOL = "1";
const LETTERS = "BCDFGHJKLMNPQRSTVWXZ"; // same letters as the Wi-Fi codes
const CODE = new RegExp(`^[${LETTERS}]{5}$`);
const HEADER = 9;
const MAX_PLAYERS = 8;
const MAX_MESSAGE = 512 * 1024;
const HOST = 1;

// Close codes, read by online_peer.gd
const OLD_VERSION = 4001, FULL = 4003, NO_ROOM = 4004, HOST_LEFT = 4010, KICKED = 4011, BAD_DATA = 4012;

// A refused HTTP upgrade can't carry a reason to the game, so accept first and then close with one.
function refuse(code, reason) {
	const [client, server] = Object.values(new WebSocketPair());
	server.accept();
	server.close(code, reason);
	return new Response(null, { status: 101, webSocket: client });
}

function randomCode() {
	let code = "";
	while (code.length < 5) {
		const n = crypto.getRandomValues(new Uint8Array(1))[0];
		if (n < 240) code += LETTERS[n % 20]; // 240 is a multiple of 20, so every letter is equally likely
	}
	return code;
}

export default {
	async fetch(request, env) {
		if (request.headers.get("Upgrade") !== "websocket") return new Response("Party Apers online codes are running.\n");
		const url = new URL(request.url);
		if (url.searchParams.get("v") !== PROTOCOL) return refuse(OLD_VERSION, "version");
		const room = (code) => env.ROOMS.get(env.ROOMS.idFromName(code));
		if (url.pathname === "/host") {
			for (let i = 0; i < 5; i++) {
				const code = randomCode();
				const answer = await room(code).fetch(new Request(`https://room/host/${code}`, request));
				if (answer.status === 101) return answer; // otherwise someone is using that code
			}
			return refuse(FULL, "busy");
		}
		const code = url.pathname.match(/^\/join\/(\w+)$/)?.[1] ?? "";
		const id = Number(url.searchParams.get("id"));
		if (!CODE.test(code) || !Number.isInteger(id) || id <= HOST || id > 0x7fffffff) return refuse(NO_ROOM, "no room");
		return room(code).fetch(new Request(`https://room/join/${id}`, request));
	},
};

export class Room extends DurableObject {
	socket(id) {
		return this.ctx.getWebSockets(String(id)).find((ws) => ws.readyState === WebSocket.OPEN);
	}

	fetch(request) {
		const [, action, value] = new URL(request.url).pathname.split("/");
		const host = this.socket(HOST);
		if (action === "host" && host) return new Response(null, { status: 409 });
		if (action === "join") {
			if (!host) return refuse(NO_ROOM, "no room");
			if (this.socket(value) || this.ctx.getWebSockets().filter((ws) => ws.readyState === WebSocket.OPEN).length >= MAX_PLAYERS) return refuse(FULL, "full");
		}
		const id = action === "host" ? HOST : Number(value);
		const [client, server] = Object.values(new WebSocketPair());
		this.ctx.acceptWebSocket(server, [String(id)]);
		server.serializeAttachment(id);
		if (id === HOST) server.send(JSON.stringify({ hosted: value }));
		else {
			host.send(JSON.stringify({ peer: id })); // the host must know the player before their first packet
			server.send(JSON.stringify({ joined: id }));
		}
		return new Response(null, { status: 101, webSocket: client });
	}

	webSocketMessage(ws, message) {
		const from = ws.deserializeAttachment();
		if (typeof message === "string") {
			if (from !== HOST) return;
			let kick;
			try { kick = JSON.parse(message).kick; } catch { return; }
			const gone = Number.isInteger(kick) && kick !== HOST && this.socket(kick);
			if (gone) {
				gone.close(KICKED, "removed");
				this.left(gone); // now, because a sleeping headset won't answer the close for a long time
			}
			return;
		}
		if (message.byteLength > MAX_MESSAGE) return ws.close(BAD_DATA, "too big");

		const bytes = new Uint8Array(message);
		const view = new DataView(message);
		const outgoing = new Map(); // socket -> packets for it, sent as one message
		const clients = from === HOST ? this.ctx.getWebSockets().filter((s) => s.readyState === WebSocket.OPEN && s.deserializeAttachment() !== HOST) : [];
		for (let at = 0; at < bytes.length; ) {
			if (at + HEADER > bytes.length) return ws.close(BAD_DATA, "bad data");
			const end = at + HEADER + view.getUint32(at + 5, true);
			if (end > bytes.length) return ws.close(BAD_DATA, "bad data");
			const target = view.getInt32(at, true);
			view.setInt32(at, from, true);
			const packet = bytes.subarray(at, end);
			// Clients only ever talk to the host. 0 means everyone, -id means everyone except id.
			const to = from !== HOST ? [this.socket(HOST)] : clients.filter((s) => {
				const id = s.deserializeAttachment();
				return target === 0 || target === id || (target < 0 && target !== -id);
			});
			for (const s of to) if (s) outgoing.has(s) ? outgoing.get(s).push(packet) : outgoing.set(s, [packet]);
			at = end;
		}
		for (const [s, packets] of outgoing) {
			const all = new Uint8Array(packets.reduce((n, p) => n + p.length, 0));
			let at = 0;
			for (const p of packets) { all.set(p, at); at += p.length; }
			try { s.send(all); } catch { /* closing, its own close event follows */ }
		}
	}

	webSocketClose(ws) {
		this.left(ws);
		try { ws.close(); } catch { /* already closed */ }
	}

	webSocketError(ws) {
		this.left(ws);
	}

	left(ws) {
		const id = ws.deserializeAttachment();
		if (id === HOST) {
			for (const s of this.ctx.getWebSockets()) if (s !== ws && s.readyState === WebSocket.OPEN) s.close(HOST_LEFT, "host left");
		} else this.socket(HOST)?.send(JSON.stringify({ left: id }));
	}
}
