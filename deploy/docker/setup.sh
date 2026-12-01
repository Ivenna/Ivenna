#!/bin/sh
# First-run preparation: .env, SSH keys, mail accounts.
# Safe to re-run; existing files are kept.
set -eu

cd "$(dirname "$0")"

: "${COMPOSE:=docker compose}"
if ! $COMPOSE version >/dev/null 2>&1; then
    printf '%s\n' 'No compose provider found. Install docker compose or podman-compose, or set COMPOSE.' >&2
    exit 1
fi

if [ ! -f .env ]; then
    cp .env.example .env
    printf '%s\n' 'Created .env — set LLM_API_KEY before starting the kernel.'
fi

set -a
. ./.env
set +a

umask 077
mkdir -p keys/memory

if [ ! -f keys/memory/id_ed25519 ]; then
    ssh-keygen -q -t ed25519 -N '' -C ivenna-docker-client -f keys/memory/id_ed25519
fi
if [ ! -f keys/memory/ssh_host_ed25519_key ]; then
    ssh-keygen -q -t ed25519 -N '' -C ivenna-docker-host -f keys/memory/ssh_host_ed25519_key
fi

host_public_key=$(cut -d ' ' -f 1,2 keys/memory/ssh_host_ed25519_key.pub)
printf 'memory %s\n' "$host_public_key" > keys/memory/known_hosts

# Paths here are container paths: the kernel mounts ./keys at /keys.
cat > keys/memory/config <<'CONFIG'
Host ivenna-memory
    HostName memory
    User memory
    Port 22
    IdentityFile /keys/memory/id_ed25519
    UserKnownHostsFile /keys/memory/known_hosts
    IdentitiesOnly yes
    StrictHostKeyChecking yes
CONFIG
chmod 600 keys/memory/id_ed25519 keys/memory/ssh_host_ed25519_key
chmod 644 keys/memory/id_ed25519.pub keys/memory/ssh_host_ed25519_key.pub keys/memory/known_hosts keys/memory/config

printf '%s\n' 'Applying the mail plan (first run takes a moment)…'
$COMPOSE --env-file .env -f compose.yaml -f mail/setup.yaml up -d --wait mail
$COMPOSE --env-file .env -f compose.yaml -f mail/setup.yaml run --rm --no-deps provision

printf '%s\n' 'Ready. Start the stack with:'
printf '  %s up -d\n' "$COMPOSE"
