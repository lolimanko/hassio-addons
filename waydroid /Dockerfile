FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

# base tools, compositor, VNC, LXC, networking, audio
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg lsb-release sudo jq kmod procps dbus \
      sway wayvnc xwayland \
      lxc iptables nftables dnsmasq-base iproute2 \
      python3 python3-gi \
      pulseaudio pulseaudio-utils ffmpeg \
    && rm -rf /var/lib/apt/lists/*

# Waydroid from the official repo
RUN curl -fsSL https://repo.waydro.id | bash \
    && apt-get update \
    && apt-get install -y --no-install-recommends waydroid \
    && rm -rf /var/lib/apt/lists/*

COPY run.sh /run.sh
RUN chmod +x /run.sh

CMD ["/run.sh"]