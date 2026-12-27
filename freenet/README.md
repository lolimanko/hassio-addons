# Freenet for Home Assistant

This add-on runs a [**Freenet**](https://freenet.org) node — the new,
Rust-based [`freenet-core`](https://github.com/freenet/freenet-core), a
fully decentralized peer-to-peer platform for building censorship-resistant
apps.

> ⚠️ This is **not** the former Freenet (which was renamed **Hyphanet** in
> 2023 — see the separate `hyphanet` add-on). The new Freenet is a
> ground-up redesign and is **not** compatible with Hyphanet.

## Accessing the node

Use the **direct port** — this is the real entry point and gives full access
to the node dashboard, dapps (River, etc.), `fdev` and the WebSocket API:

```
http://homeassistant.local:8888/
```

(or your own hostname, e.g. `http://buvi.duckdns.org:8888/` — remember to set
`allowed_host`, see below.)

### Ingress vs. direct — which to use

| | Home Assistant **ingress** (Web UI button) | **Direct** port `:8888` |
|---|---|---|
| Node **dashboard** | ✅ works | ✅ works |
| Contract **apps** (River, etc.) | ❌ not supported | ✅ fully works |

**Use the direct port for apps.** Contract apps can't run through HA ingress,
and this is a hard limitation of how the apps are built, not something the
add-on can work around:

- Each app runs in an **origin-isolated sandbox** (`sandbox` without
  `allow-same-origin`), so its requests have no origin and **HA's own ingress
  layer rejects them (401)** before they ever reach the add-on.
- The app's WASM **injects absolute, origin-root asset URLs** (`/v1/contract/
  web/<key>/assets/...`) at runtime and **registers its own service worker** —
  both assume the app owns the origin root, and neither can be rewritten by a
  reverse proxy (absolute paths ignore `<base>`; runtime-injected DOM is invisible
  to nginx `sub_filter`).

Fully supporting apps over ingress would require upstream `freenet-core`/app
support for serving under a base path. Until then: **dashboard → ingress,
apps → direct.**

## Running dapps (important): `allowed_host`

The node derives its browser security policy (CSP) and validates each dapp's
WebSocket from the **`Host` header** of your request. So when you reach the
node over a **hostname** (a DuckDNS domain, a custom domain, anything that
isn't `localhost` or a LAN IP), list that hostname in the `allowed_host`
option — otherwise the browser blocks the dapp's scripts and the
`/permission/events/ws` socket.

Just the **hostname**, no port needed:

```
buvi.duckdns.org
```

- The add-on registers the right port variants for you (the direct `:8888`
  port and the bare host), so you don't have to type the port.
- Several? Separate with spaces or commas: `buvi.duckdns.org, myhost`
- Front it with your own reverse proxy on a non-standard port? Then give the
  explicit `host:port` as well (e.g. `buvi.duckdns.org:9443`).
- **LAN IPs** (`192.168.x.x`) and `localhost` are accepted automatically — no
  need to list them, and **HAOS ingress keeps working** regardless (it reaches
  the node over loopback), so ingress and direct access work at the same time.

## Ports

| Port | Purpose |
|------|---------|
| `8888/tcp` (host) | Direct access to the node dashboard / client API / dapps |
| `31337/udp` | Freenet P2P network listener |

Forwarding `31337/udp` on your router improves connectivity and lets your
node accept inbound peer connections, but it is **not required** — the node
also works outbound-only behind NAT. The port is configurable (`network_port`).

## Data persistence

All node data (config, keys, contract store, gateway cache) is stored in:

```
/addon_configs/XXXXXXXX_freenet
```

Consider disabling this add-on's folder in Home Assistant backups to keep
backup size down, as the contract store can grow.

## Updating & versioning

This add-on ships a **pinned** `freenet-core` release and has the node's
auto-update **disabled** (an immutable container can't update itself without
crash-looping).

The add-on `version:` in `config.yaml` encodes both things:

- `1.0.0` → freenet-core **v1.0.0**
- `1.0.0.1` → freenet-core **v1.0.0**, add-on rebuild **1** (ship add-on-only
  fixes without changing the binary — the 4th part keeps Home Assistant
  seeing it as newer)
- `1.0.1` → freenet-core **v1.0.1**

Bump it to the release you want; CI rebuilds the images and HA offers the
update. Freenet ships protocol updates fairly often, so keep it reasonably
current.

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `network_port` | `31337` | UDP port for the P2P network listener |
| `allowed_host` | — | External hostname(s) you reach the node at, e.g. `buvi.duckdns.org` (no port needed; see above) |
| `http_auth` | `false` | Require HTTP basic auth on the direct (8888) port |
| `auth_user` / `auth_pass` | — | Credentials when `http_auth` is on |
| `ssl` | `false` | Serve the direct port over HTTPS |
| `certfile` / `keyfile` | `fullchain.pem` / `privkey.pem` | Files in `/ssl` |

## Security notes

- 🔐 The node's client API (port 7509 inside the container) is bound to
  **loopback only** and reached through nginx. Anything that can reach it
  can read and modify your contract state, identities and keys.
- ⚠️ Never expose port `8888` publicly without enabling `http_auth`/`ssl`.
- 📜 The node runs as an unprivileged user inside the container.

## License

`freenet-core` is licensed under the **GNU AGPLv3** — see `LICENSE.md`.
