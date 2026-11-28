#!/usr/bin/env bash
# devbox entrypoint: bring up services as root, then hand the main process
# to the `hermes` user.
set -uo pipefail

log() { echo "[entrypoint] $*"; }

# Make hermes-installed commands resolvable in non-interactive shells.
export PATH=/home/hermes/.local/bin:/opt/venv/bin:$PATH

# --------------------------------------------------------------- hermes state
# /home/hermes/.hermes is normally a host volume; on first boot (empty
# volume) seed it from the image so the hermes command, venv and code exist.
HDIR=/home/hermes/.hermes
if [ ! -e "$HDIR" ] || [ -z "$(ls -A "$HDIR" 2>/dev/null)" ]; then
  if [ -d /opt/hermes-seed ]; then
    log "seeding $HDIR from /opt/hermes-seed"
    mkdir -p "$HDIR"
    cp -a /opt/hermes-seed/. "$HDIR"/
  fi
  chown -R hermes:hermes "$HDIR"
fi

# --------------------------------------------------------------- ssh keys
mkdir -p /home/hermes/.ssh
chmod 700 /home/hermes/.ssh
if [ ! -s /home/hermes/.ssh/authorized_keys ]; then
  if [ -f /host-static/.ssh/authorized_keys ]; then
    log "using SSH keys from /host-static/.ssh/authorized_keys"
    install -m 600 -o hermes -g hermes \
      /host-static/.ssh/authorized_keys /home/hermes/.ssh/authorized_keys
  elif [ -n "${SSH_AUTHORIZED_KEYS:-}" ]; then
    log "writing SSH keys from SSH_AUTHORIZED_KEYS (';' separates keys)"
    echo -e "${SSH_AUTHORIZED_KEYS//;/\\n}" > /home/hermes/.ssh/authorized_keys
    chmod 600 /home/hermes/.ssh/authorized_keys
  fi
fi
chown -R hermes:hermes /home/hermes/.ssh

# --------------------------------------------------------------- sshd
mkdir -p /run/sshd
/usr/sbin/sshd
log "sshd listening on :22 (user: hermes, keys only)"

# --------------------------------------------------------------- postgres
if [ "${PGSTART:-1}" = "1" ]; then
  mkdir -p /var/run/postgresql
  chown postgres:postgres /var/run/postgresql
  if [ ! -f /var/lib/postgresql/16/main/PG_VERSION ]; then
    log "creating postgres 16 cluster"
    pg_createcluster 16 main
  fi
  # Reachable from the host (5432 is port-mapped) + hermes role rule.
  mkdir -p /etc/postgresql/16/main/conf.d
  echo "listen_addresses = '*'" > /etc/postgresql/16/main/conf.d/00-devbox.conf
  if ! grep -q "host all hermes 0.0.0.0/0" /etc/postgresql/16/main/pg_hba.conf; then
    echo "host all hermes 0.0.0.0/0 scram-sha-256" >> /etc/postgresql/16/main/pg_hba.conf
  fi
  pg_ctlcluster 16 main start
  for _ in $(seq 1 30); do
    su -s /bin/bash postgres -c 'pg_isready -q' && break
    sleep 1
  done
  if ! su -s /bin/bash postgres \
      -c "psql -tAc \"SELECT 1 FROM pg_roles WHERE rolname='hermes'\"" | grep -q 1; then
    log "creating role 'hermes' (superuser, password hermes) + database 'dev'"
    su -s /bin/bash postgres \
      -c "psql -c \"CREATE ROLE hermes LOGIN SUPERUSER PASSWORD 'hermes'\""
    su -s /bin/bash postgres -c "createdb -O hermes dev"
  fi
  log "postgres ready: psql -U hermes -h 127.0.0.1 dev   (password: hermes)"
else
  log "PGSTART=0: postgres not started"
fi

# --------------------------------------------------------------- llama server
if [ "${LLM_SERVER:-0}" = "1" ]; then
  if [ -z "${MODEL:-}" ] || [ ! -f "${MODEL}" ]; then
    log "LLM_SERVER=1 but MODEL unset or missing (e.g. MODEL=/models/foo.gguf)"
  else
    if [ -z "${LLM_DEVICE:-}" ]; then
      # Default to the NVIDIA device index when present, else llama.cpp's default.
      LLM_DEVICE=$(llama-cli --list-devices 2>/dev/null | grep -in 'nvidia' \
        | head -n1 | sed -n 's/.*[Vv]ulkan[[:space:]]*\([0-9]\+\).*/\1/p')
      log "auto-selected LLM_DEVICE='${LLM_DEVICE:-<default>}'"
    fi
    LLA_DEV=()
    [ -n "${LLM_DEVICE:-}" ] && LLA_DEV=(--device "${LLM_DEVICE}")
    log "starting llama-server: ${MODEL} -> :${LLM_PORT:-8080} ${LLA_DEV[*]:-}"
    nohup llama-server -m "${MODEL}" \
        --host 0.0.0.0 --port "${LLM_PORT:-8080}" \
        --ctx-size "${CTX_SIZE:-8192}" \
        "${LLA_DEV[@]:-}" >> /var/log/llama-server.log 2>&1 &
  fi
else
  log "LLM_SERVER=0: llama server not started"
fi

# --------------------------------------------------------------- hand off
CMD="${*:-bash}"
exec su -s /bin/bash hermes -c "exec ${CMD}"
