#!/bin/bash
set -e

: "${FREENET_USER:=freenet}"
: "${FREENET_UID:=1000}"
: "${FREENET_GID:=1000}"
: "${FREENET_DATA:=/config}"

echo "entrypoint: current user $(whoami)"

# Persistent data lives in the add-on config volume; make sure the
# unprivileged node user owns it.
chown -R "${FREENET_UID}:${FREENET_GID}" "${FREENET_DATA}" || true

OPTIONS=/data/options.json

# ---- optional HTTP basic auth on the direct (port 80) listener -------
http_auth=$(jq -r '.http_auth' "${OPTIONS}")
auth_user=$(jq -r '.auth_user' "${OPTIONS}")
auth_pass=$(jq -r '.auth_pass' "${OPTIONS}")

if [ "${http_auth}" = "true" ]; then
    echo "entrypoint: enabling HTTP basic auth"
    htpasswd -c -b /.htpasswd "${auth_user}" "${auth_pass}"
    chmod 644 /.htpasswd
    sed -i 's/##auth_basic##/auth_basic "Restricted Access";/' /etc/nginx/nginx.conf
    sed -i 's|##auth_basic_user_file##|auth_basic_user_file /.htpasswd;|' /etc/nginx/nginx.conf
fi

# ---- optional TLS on the direct (port 80) listener -------------------
ssl=$(jq -r '.ssl' "${OPTIONS}")
certfile=$(jq -r '.certfile' "${OPTIONS}")
keyfile=$(jq -r '.keyfile' "${OPTIONS}")

if [ "${ssl}" = "true" ]; then
    echo "entrypoint: enabling SSL"
    sed -i "s/listen 80;/listen 80 ssl;/g" /etc/nginx/nginx.conf
    sed -i "s|##certfile##;|ssl_certificate /ssl/${certfile};|" /etc/nginx/nginx.conf
    sed -i "s|##keyfile##;|ssl_certificate_key /ssl/${keyfile};|" /etc/nginx/nginx.conf
else
    echo "entrypoint: SSL disabled"
fi

nginx -v
nginx -t
nginx

# Hand off to the node as the unprivileged user (stays in foreground).
exec gosu "${FREENET_USER}" /usr/local/bin/run.sh
