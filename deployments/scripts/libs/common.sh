#!/bin/bash

COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$COMMON_DIR/../../.." 2>/dev/null && pwd)"
if [ ! -f "$REPO_ROOT/compose.yml" ]; then
    REPO_ROOT="$(cd "$COMMON_DIR/../.." 2>/dev/null && pwd)"
fi

common::_load_env_file() {
    local env_file="$1"
    [ -f "$env_file" ] || return 0
    local line key val
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ "$line" =~ ^[[:space:]]*$ ]] && continue
        [[ "$line" != *=* ]] && continue

        key="${line%%=*}"
        val="${line#*=}"

        key="${key#"${key%%[![:space:]]*}"}"
        key="${key%"${key##*[![:space:]]}"}"
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue

        if [[ "$val" =~ ^\"(.*)\"$ ]]; then
            val="${BASH_REMATCH[1]}"
        elif [[ "$val" =~ ^\'(.*)\'$ ]]; then
            val="${BASH_REMATCH[1]}"
        fi

        export "$key=$val"
    done < "$env_file"
}

if [ -f "$REPO_ROOT/.env" ]; then
    common::_load_env_file "$REPO_ROOT/.env"
elif [ -f "$REPO_ROOT/.env.prod" ]; then
    common::_load_env_file "$REPO_ROOT/.env.prod"
elif [ -f "$REPO_ROOT/.env.dev" ]; then
    common::_load_env_file "$REPO_ROOT/.env.dev"
fi

export REPO_ROOT
export BACKUP_DIR="${BACKUP_DIR:-$REPO_ROOT/volumes/backups}"
export KEYS_DIR="${KEYS_DIR:-$REPO_ROOT/keys}"
export CONTAINER_APP="${CONTAINER_APP:-chatnip-core}"
export CONTAINER_BACKUP="${CONTAINER_BACKUP:-chatnip-backup}"
export S3_BACKUP_BUCKET="${AWS_S3_BUCKET:-}"

if [ -t 1 ] || [ -n "$FORCE_COLOR" ]; then
    BOLD='\033[1m'
    BLUE='\033[0;34m'
    GREEN='\033[0;32m'
    RED='\033[0;31m'
    YELLOW='\033[1;33m'
    CYAN='\033[0;36m'
    DIM='\033[2m'
    NC='\033[0m'
else
    BOLD=''
    BLUE=''
    GREEN=''
    RED=''
    YELLOW=''
    CYAN=''
    DIM=''
    NC=''
fi

log_info()    { echo -e "[$(date +'%Y-%m-%d %H:%M:%S')] ${CYAN}ℹ️  $1${NC}"; }
log_success() { echo -e "[$(date +'%Y-%m-%d %H:%M:%S')] ${GREEN}✅ $1${NC}"; }
log_warn()    { echo -e "[$(date +'%Y-%m-%d %H:%M:%S')] ${YELLOW}⚠️  $1${NC}"; }
log_error()   { echo -e "[$(date +'%Y-%m-%d %H:%M:%S')] ${RED}❌ $1${NC}"; }

common::docker_compose() {
    docker compose -f "$REPO_ROOT/compose.yml" "$@"
}

common::resolve_gpg_pub_key() {
    local configured="${BACKUP_GPG_PUBLIC_KEY_PATH:-/keys/backup-public.asc}"
    local host_candidate="$KEYS_DIR/$(basename "$configured")"

    if [ -f "$host_candidate" ]; then
        echo "$host_candidate"
        return 0
    elif [ -f "$configured" ]; then
        echo "$configured"
        return 0
    fi

    echo "$host_candidate"
    return 1
}
