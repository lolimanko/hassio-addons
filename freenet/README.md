# Freenet for Home Assistant

This add-on runs a [**Freenet**](https://freenet.org) node — the new,
Rust-based [`freenet-core`](https://github.com/freenet/freenet-core), a
fully decentralized peer-to-peer platform for building censorship-resistant
apps.

> ⚠️ This is **not** the former Freenet (which was renamed **Hyphanet** in
> 2023 — see the separate `hyphanet` add-on). The new Freenet is a
> ground-up redesign and is **not** compatible with Hyphanet.

## Accessing the node

1. Start the add-on and wait ~1 minute while it connects to the network.
2. Open the **Web UI** (ingress) — this shows the node **dashboard** with
   its status and peer connections.

For **dapps**, the **`fdev`** tool, or the raw WebSocket client API, use the
direct port instead (ingress rewrites paths and is best for the dashboard):

```
http://homeassistant.local:8888/
```

## Ports

| Port | Purpose |
|------|---------|
| `8888/tcp` (host) | Direct access to the node dashboard / client API |
| `31337/udp` | Freenet P2P network listener |

Forwarding `31337/udp` on your router improves connectivity and lets your
node accept inbound peer connections, but it is **not required** — the node
also works outbound-only behind NAT.

The port can be changed in the add-on **Configuration** tab (`network_port`).

## Data persistence

All node data (config, keys, contract store, gateway cache) is stored in:

```
/addon_configs/XXXXXXXX_freenet
```

Consider disabling this add-on's folder in Home Assistant backups to keep
backup size down, as the contract store can grow.

## Updating

This add-on ships a **pinned** `freenet-core` release and has the node's
auto-update **disabled** (an immutable container can't update itself without
crash-looping). To update:

- Bump the `version:` in `freenet/config.yaml` to the desired `freenet-core`
  release (e.g. `1.0.1`). The CI workflow rebuilds the images and Home
  Assistant offers the update.

Because Freenet ships protocol updates fairly often, it's worth keeping the
pinned version reasonably current.

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `network_port` | `31337` | UDP port for the P2P network listener |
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
