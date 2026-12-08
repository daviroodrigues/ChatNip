#!/bin/bash

cloud::is_configured() {
    [ -n "${S3_BACKUP_BUCKET:-$AWS_S3_BUCKET}" ]
}

cloud::_bucket() {
    echo "${S3_BACKUP_BUCKET:-$AWS_S3_BUCKET}"
}

cloud::_container_running() {
    docker ps --format '{{.Names}}' 2>/dev/null | grep -q "^${CONTAINER_BACKUP}$"
}

cloud::_has_host_aws() {
    command -v aws >/dev/null 2>&1 && [ -n "${AWS_ACCESS_KEY_ID:-}" ] && [ -n "${AWS_SECRET_ACCESS_KEY:-}" ]
}

cloud::run_aws() {
    local endpoint_args=()
    if [ -n "${AWS_ENDPOINT_URL:-}" ]; then
        endpoint_args=(--endpoint-url "$AWS_ENDPOINT_URL")
    fi

    if cloud::_container_running; then
        docker exec -i "$CONTAINER_BACKUP" aws "${endpoint_args[@]}" "$@"
        return $?
    fi

    if cloud::_has_host_aws; then
        aws "${endpoint_args[@]}" "$@"
        return $?
    fi

    return 125
}

cloud::check_health() {
    if ! cloud::is_configured; then
        echo "unconfigured|0"
        return 0
    fi

    if ! cloud::_container_running && ! cloud::_has_host_aws; then
        echo "container_stopped|0"
        return 0
    fi

    local bucket
    bucket=$(cloud::_bucket)

    if cloud::run_aws s3 ls "s3://${bucket}/" >/dev/null 2>&1; then
        local count
        count=$(cloud::run_aws s3 ls "s3://${bucket}/" --recursive 2>/dev/null | grep -E '\.(gpg|enc|gz)$' | wc -l | tr -d ' ')
        echo "online|${count}"
    else
        echo "offline|0"
    fi
}

cloud::list_files() {
    cloud::is_configured || return 1
    local bucket
    bucket=$(cloud::_bucket)
    cloud::run_aws s3 ls "s3://${bucket}/" --recursive 2>/dev/null | grep -E '\.(gpg|enc|gz)$' | awk '{print $4, $3}'
}

cloud::find_file() {
    local target="$1"
    [ -z "$target" ] && return 1
    cloud::is_configured || return 1

    local clean_target="${target#./}"
    clean_target="${clean_target#/}"
    local base_name
    base_name="$(basename "$clean_target")"

    local exact_match=""
    local base_match=""
    local rel_path size_bytes

    while read -r rel_path size_bytes; do
        [ -z "$rel_path" ] && continue
        if [ "$rel_path" = "$clean_target" ]; then
            exact_match="$rel_path"
            break
        fi
        if [ -z "$base_match" ] && [ "$(basename "$rel_path")" = "$base_name" ]; then
            base_match="$rel_path"
        fi
    done < <(cloud::list_files)

    if [ -n "$exact_match" ]; then
        echo "$exact_match"
        return 0
    elif [ -n "$base_match" ]; then
        echo "$base_match"
        return 0
    fi

    return 1
}

cloud::latest_file() {
    cloud::is_configured || return 1
    local bucket
    bucket=$(cloud::_bucket)
    local latest
    latest=$(cloud::run_aws s3 ls "s3://${bucket}/" --recursive 2>/dev/null | grep -E '\.(gpg|enc|gz)$' | sort -k1,2 -r | head -n 1 | awk '{print $4}')
    if [ -n "$latest" ]; then
        echo "$latest"
        return 0
    fi
    return 1
}

cloud::upload_file() {
    local local_filepath="$1"
    local dest_rel_path="$2"

    if [ ! -f "$local_filepath" ]; then
        return 1
    fi
    cloud::is_configured || return 1

    if [ -z "$dest_rel_path" ]; then
        dest_rel_path=$(basename "$local_filepath")
    fi
    dest_rel_path="${dest_rel_path#/}"

    local bucket
    bucket=$(cloud::_bucket)

    cloud::run_aws s3 cp - "s3://${bucket}/${dest_rel_path}" --no-progress < "$local_filepath"
}

cloud::download_file() {
    local s3_rel_path="$1"
    local dest_dir="${2:-$BACKUP_DIR}"
    s3_rel_path="${s3_rel_path#/}"
    local full_dest="${dest_dir}/${s3_rel_path}"
    local tmp_dest="${full_dest}.tmp.$$"

    cloud::is_configured || return 1

    mkdir -p "$(dirname "$full_dest")"

    local bucket
    bucket=$(cloud::_bucket)

    if cloud::run_aws s3 cp "s3://${bucket}/${s3_rel_path}" - --no-progress > "$tmp_dest"; then
        if [ -s "$tmp_dest" ]; then
            mv "$tmp_dest" "$full_dest"
            return 0
        fi
    fi

    rm -f "$tmp_dest"
    return 1
}
