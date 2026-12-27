# =====================================================================
# Freenet (freenet.org) Home Assistant add-on
#
# The new Rust Freenet core ships prebuilt, statically-linked musl
# binaries for x86_64 and aarch64 on GitHub releases, so there is no
# need to compile anything: we just download the binary for the target
# architecture, verify its SHA-256, and drop it into a slim runtime
# with nginx in front (for HAOS ingress + optional auth/ssl).
#
# The version is pinned via the FREENET_VERSION build-arg, which the CI
# workflow fills from config.yaml's `version:` line so the two stay in
# sync. Bump config.yaml's version to ship a new release.
# =====================================================================

ARG FREENET_VERSION=1.0.0

# ----------------------------- builder -------------------------------
FROM debian:bookworm-slim AS builder

ARG FREENET_VERSION
ARG TARGETARCH

RUN apt-get update && apt-get install -y --no-install-recommends \
        curl \
        ca-certificates \
        tar \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    case "${TARGETARCH}" in \
        amd64) RUST_ARCH="x86_64" ;; \
        arm64) RUST_ARCH="aarch64" ;; \
        *) echo "Unsupported TARGETARCH: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    TARGET="${RUST_ARCH}-unknown-linux-musl"; \
    BASE="https://github.com/freenet/freenet-core/releases/download/v${FREENET_VERSION}"; \
    cd /tmp; \
    echo "Downloading freenet-${TARGET} v${FREENET_VERSION}..."; \
    curl -fsSL --retry 3 --connect-timeout 30 -o freenet.tar.gz "${BASE}/freenet-${TARGET}.tar.gz"; \
    curl -fsSL --retry 3 --connect-timeout 30 -o SHA256SUMS.txt "${BASE}/SHA256SUMS.txt"; \
    EXPECT="$(grep -E "freenet-${TARGET}\.tar\.gz$" SHA256SUMS.txt | head -1 | awk '{print $1}')"; \
    test -n "${EXPECT}"; \
    echo "${EXPECT}  freenet.tar.gz" | sha256sum -c -; \
    mkdir -p /out; \
    tar -xzf freenet.tar.gz -C /out; \
    chmod +x /out/freenet; \
    /out/freenet --version

# ----------------------------- runtime -------------------------------
FROM debian:bookworm-slim

ARG FREENET_VERSION
ENV FREENET_VERSION=${FREENET_VERSION}

ENV FREENET_USER=freenet \
    FREENET_UID=1000 \
    FREENET_GID=1000 \
    FREENET_DATA=/config

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        nginx \
        jq \
        gosu \
        apache2-utils \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd --gid ${FREENET_GID} ${FREENET_USER} && \
    useradd --uid ${FREENET_UID} --gid ${FREENET_GID} --shell /bin/bash --create-home ${FREENET_USER}

COPY --from=builder /out/freenet /usr/local/bin/freenet

COPY nginx.conf /etc/nginx/nginx.conf
COPY run.sh /usr/local/bin/run.sh
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY ingress.html /opt/freenet-ingress/ingress.html.tmpl

RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/run.sh /usr/local/bin/freenet

# 80  -> nginx (direct access, mapped to host 8888 by config.yaml)
# 31337/udp -> Freenet P2P network listener
EXPOSE 80
EXPOSE 31337/udp

VOLUME [ "/config" ]

ENTRYPOINT [ "/usr/local/bin/entrypoint.sh" ]
CMD [ "start" ]
