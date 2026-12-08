#!/bin/bash

local::count_backups() {
    if [ ! -d "$BACKUP_DIR" ]; then
        echo "0"
        return
    fi
    find "$BACKUP_DIR" -type f \( -name "*.gpg" -o -name "*.enc" -o -name "*.sqlite.gz*" \) 2>/dev/null | wc -l | tr -d ' '
}

local::list_files() {
    if [ ! -d "$BACKUP_DIR" ]; then
        return 0
    fi
    find "$BACKUP_DIR" -type f \( -name "*.gpg" -o -name "*.enc" -o -name "*.sqlite.gz*" \) 2>/dev/null | while IFS= read -r f; do
        [ -z "$f" ] && continue
        echo "${f#$BACKUP_DIR/}"
    done | sort -r
}

local::find_file() {
    local target="$1"
    [ -z "$target" ] && return 1

    if [ -f "$target" ]; then
        echo "$target"
        return 0
    fi

    local clean_target="${target#./}"
    clean_target="${clean_target#/}"

    if [ -f "$BACKUP_DIR/$clean_target" ]; then
        echo "$BACKUP_DIR/$clean_target"
        return 0
    fi

    if [ -d "$BACKUP_DIR" ]; then
        local found
        found=$(find "$BACKUP_DIR" -type f -name "$(basename "$clean_target")" 2>/dev/null | head -n 1)
        if [ -n "$found" ] && [ -f "$found" ]; then
            echo "$found"
            return 0
        fi
    fi

    return 1
}

local::latest_file() {
    if [ ! -d "$BACKUP_DIR" ]; then
        return 1
    fi
    local latest
    latest=$(find "$BACKUP_DIR" -type f \( -name "*.gpg" -o -name "*.enc" -o -name "*.sqlite.gz*" \) -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n 1 | cut -d' ' -f2-)
    if [ -n "$latest" ] && [ -f "$latest" ]; then
        echo "${latest#$BACKUP_DIR/}"
        return 0
    fi
    return 1
}

local::file_size() {
    local filepath="$1"
    du -h "$filepath" 2>/dev/null | cut -f1
}
