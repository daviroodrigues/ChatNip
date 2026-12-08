#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/libs/common.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/libs/ui.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/libs/local.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/libs/cloud.sh"

DB_PATH_IN_CONTAINER="${CHATNIP_DB_PATH:-/data/whatsapp.db}"

usage() {
    echo ""
    echo -e "  ${BCYAN}Uso:${NC} ./restore.sh [OPÇÕES] <arquivo|--latest> [chave-privada.asc|-]"
    echo ""
    echo -e "  ${WHITE}Opções:${NC}"
    echo -e "    --source=auto|local|cloud   Onde buscar o backup (padrão: auto = local primeiro, depois nuvem)"
    echo -e "    --latest                    Seleciona automaticamente o backup mais recente"
    echo -e "    -y, --yes                   Pula a confirmação interativa"
    echo -e "    -h, --help                  Exibe esta ajuda"
    echo ""
    echo -e "  ${WHITE}Exemplos:${NC}"
    echo -e "    ./restore.sh --latest"
    echo -e "    ./restore.sh --source=local --latest"
    echo -e "    ./restore.sh daily/whatsapp-backup-2026-11-10_02-00-00.sqlite.gz.gpg"
    echo -e "    cat chave-privada.asc | ./restore.sh --latest -"
    echo ""
}

SOURCE_MODE="auto"
USE_LATEST=false
AUTO_CONFIRM=false
POSITIONAL_ARGS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --source=*)
            SOURCE_MODE="${1#*=}"
            shift
            ;;
        --source)
            SOURCE_MODE="$2"
            shift 2
            ;;
        --latest)
            USE_LATEST=true
            shift
            ;;
        -y|--yes)
            AUTO_CONFIRM=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            POSITIONAL_ARGS+=("$1")
            shift
            ;;
    esac
done

case "$SOURCE_MODE" in
    auto|local|cloud) ;;
    *)
        ui::error "Origem inválida: '${SOURCE_MODE}'. Use: auto, local ou cloud."
        exit 1
        ;;
esac

TARGET_INPUT=""
GPG_KEY_ARG=""

if [ "$USE_LATEST" = true ]; then
    GPG_KEY_ARG="${POSITIONAL_ARGS[0]:-}"
else
    TARGET_INPUT="${POSITIONAL_ARGS[0]:-}"
    GPG_KEY_ARG="${POSITIONAL_ARGS[1]:-}"
fi

if [ "$USE_LATEST" = false ] && [ -z "$TARGET_INPUT" ]; then
    usage
    exit 1
fi

BACKUP_FILE=""
SOURCE_USED=""

resolve_from_local() {
    if [ "$USE_LATEST" = true ]; then
        local latest_rel
        latest_rel=$(local::latest_file) || return 1
        BACKUP_FILE="$BACKUP_DIR/$latest_rel"
        SOURCE_USED="local"
        return 0
    fi

    local found
    found=$(local::find_file "$TARGET_INPUT") || return 1
    BACKUP_FILE="$found"
    SOURCE_USED="local"
    return 0
}

resolve_from_cloud() {
    if ! cloud::is_configured; then
        return 1
    fi

    local s3_rel=""
    if [ "$USE_LATEST" = true ]; then
        s3_rel=$(cloud::latest_file) || return 1
    else
        s3_rel=$(cloud::find_file "$TARGET_INPUT") || return 1
    fi

    ui::step "Baixando backup da nuvem: ${WHITE}${s3_rel}${NC}..."
    if cloud::download_file "$s3_rel" "$BACKUP_DIR"; then
        BACKUP_FILE="$BACKUP_DIR/$s3_rel"
        SOURCE_USED="cloud"
        ui::success "Backup salvo no cache local: ${DIM}${BACKUP_FILE}${NC}"
        return 0
    fi

    ui::error "Falha ao baixar backup da nuvem: ${s3_rel}"
    return 1
}

if [ "$SOURCE_MODE" = "local" ]; then
    resolve_from_local || true
elif [ "$SOURCE_MODE" = "cloud" ]; then
    resolve_from_cloud || true
else
    if ! resolve_from_local; then
        ui::info "Arquivo não encontrado neste servidor. Buscando na nuvem..."
        resolve_from_cloud || true
    fi
fi

if [ -z "$BACKUP_FILE" ] || [ ! -f "$BACKUP_FILE" ]; then
    if [ "$USE_LATEST" = true ]; then
        ui::error "Nenhum backup encontrado (origem: ${SOURCE_MODE})."
    else
        ui::error "Backup não encontrado (origem: ${SOURCE_MODE}): ${TARGET_INPUT}"
    fi
    ui::info "Execute ${WHITE}make backup-manager${NC} para ver todos os backups disponíveis."
    exit 1
fi

REL_DISPLAY="${BACKUP_FILE#$BACKUP_DIR/}"
META=$(ui::format_backup_meta "$REL_DISPLAY")
IFS='|' read -r FRIENDLY_DATE FRIENDLY_TIER <<< "$META"
FILE_SIZE=$(du -h "$BACKUP_FILE" | cut -f1)

if [ "$SOURCE_USED" = "cloud" ]; then
    SOURCE_LABEL="${BBLUE}☁  Nuvem (baixado para cache local)${NC}"
else
    SOURCE_LABEL="${BGREEN}⚡ Local (restauração rápida)${NC}"
fi

ui::header "Assistente de Restauração"
ui::box_start "Resumo da Restauração" "$CYAN"
ui::box_line "${GRAY}Data:${NC}     ${WHITE}${FRIENDLY_DATE}${NC} ${GRAY}(${FRIENDLY_TIER})${NC}"
ui::box_line "${GRAY}Origem:${NC}   ${SOURCE_LABEL}"
ui::box_line "${GRAY}Tamanho:${NC}  ${WHITE}${FILE_SIZE}${NC}"
ui::box_line "${GRAY}Arquivo:${NC}  ${DIM}${REL_DISPLAY}${NC}"
ui::box_line "${GRAY}Destino:${NC}  ${WHITE}${CONTAINER_APP}${NC}${GRAY}:${DB_PATH_IN_CONTAINER}${NC}"
ui::box_end "$CYAN"
echo ""

ui::box_start "Atenção" "$RED"
ui::box_line "${BRED}O banco de dados atual será substituído por este backup.${NC}"
ui::box_line "${GRAY}Sessões e dados posteriores a esta data serão sobrescritos.${NC}"
ui::box_end "$RED"
echo ""

if [ "$GPG_KEY_ARG" != "-" ] && [ "$AUTO_CONFIRM" = false ]; then
    printf "  ${BYELLOW}▸${NC} Digite ${WHITE}RESTAURAR${NC} para confirmar (ou Enter para cancelar): "
    read -r reply
    if [ "$reply" != "RESTAURAR" ] && [ "$reply" != "RESTORE" ]; then
        echo ""
        ui::warn "Operação cancelada. Nenhuma alteração foi feita."
        exit 0
    fi
    echo ""
fi

TEMP_DECRYPTED="/tmp/whatsapp_restore_$$.sqlite.gz"
TEMP_DB="/tmp/whatsapp_restore_$$.db"
TEMP_GPG_HOME=""

cleanup() {
    ui::cursor_show
    rm -f "$TEMP_DECRYPTED" "$TEMP_DB"
    if [ -n "$TEMP_GPG_HOME" ] && [ -d "$TEMP_GPG_HOME" ]; then
        find "$TEMP_GPG_HOME" -type f -exec rm -f {} + 2>/dev/null || true
        rm -rf "$TEMP_GPG_HOME"
    fi
}
trap cleanup EXIT

if [[ "$BACKUP_FILE" == *.gpg ]]; then
    TEMP_GPG_HOME=$(mktemp -d /tmp/chatnip-restore-gpg-XXXXXX)
    chmod 700 "$TEMP_GPG_HOME"

    KEY_IMPORTED=false
    USE_HOST_GPG=false

    if [ -n "$GPG_KEY_ARG" ]; then
        if [ "$GPG_KEY_ARG" = "-" ]; then
            ui::step "Lendo chave privada via entrada padrão (STDIN)..."
            GNUPGHOME="$TEMP_GPG_HOME" gpg --batch --quiet --import - 2>/dev/null || true
            KEY_IMPORTED=true
        elif [ -f "$GPG_KEY_ARG" ]; then
            ui::step "Carregando chave privada de ${WHITE}${GPG_KEY_ARG}${NC}..."
            GNUPGHOME="$TEMP_GPG_HOME" gpg --batch --quiet --import "$GPG_KEY_ARG" 2>/dev/null || true
            KEY_IMPORTED=true
        else
            ui::error "Arquivo de chave privada não encontrado: ${GPG_KEY_ARG}"
            exit 1
        fi
    fi

    if [ "$KEY_IMPORTED" = false ]; then
        HOST_HAS_KEY=$(gpg --list-secret-keys --with-colons 2>/dev/null | awk -F: '/^sec/{print $5; exit}')
        if [ -n "$HOST_HAS_KEY" ]; then
            ui::info "Chave privada encontrada no chaveiro local."
            USE_HOST_GPG=true
        else
            key_items=(
                "Informar caminho de arquivo|Ex: /tmp/minha-chave.asc"
                "Colar chave no terminal|Cole o bloco de texto da sua chave privada"
                "Cancelar|Abortar a restauração"
            )
            if ! ui::menu "" "Chave Privada Necessária" "${key_items[@]}"; then
                ui::warn "Operação cancelada."
                exit 0
            fi

            case "$UI_MENU_RESULT" in
                0)
                    echo ""
                    printf "  ${CYAN}▸${NC} Caminho do arquivo da chave privada: "
                    read -r priv_path
                    if [ ! -f "$priv_path" ]; then
                        ui::error "Arquivo não encontrado: ${priv_path}"
                        exit 1
                    fi
                    GNUPGHOME="$TEMP_GPG_HOME" gpg --batch --quiet --import "$priv_path" 2>/dev/null || true
                    ;;
                1)
                    echo ""
                    ui::info "Cole a chave privada abaixo. Ao terminar, digite ${WHITE}EOF${NC} e pressione Enter (ou Ctrl+D):"
                    echo ""
                    KEY_BUFFER=""
                    while IFS= read -r line; do
                        [ "$line" = "EOF" ] && break
                        KEY_BUFFER+="$line"$'\n'
                    done
                    echo "$KEY_BUFFER" | GNUPGHOME="$TEMP_GPG_HOME" gpg --batch --quiet --import 2>/dev/null || true
                    ;;
                *)
                    ui::warn "Operação cancelada."
                    exit 0
                    ;;
            esac
            echo ""
        fi
    fi

    ui::step "${GRAY}[1/5]${NC} Descriptografando backup..."
    GPG_DECRYPT_FLAGS=(--yes --decrypt --output "$TEMP_DECRYPTED")
    if [ "$GPG_KEY_ARG" = "-" ]; then
        GPG_DECRYPT_FLAGS=(--batch "${GPG_DECRYPT_FLAGS[@]}")
    fi

    if [ "$USE_HOST_GPG" = true ]; then
        if ! gpg "${GPG_DECRYPT_FLAGS[@]}" "$BACKUP_FILE"; then
            ui::error "Falha ao descriptografar com a chave do ambiente."
            exit 1
        fi
    else
        if ! GNUPGHOME="$TEMP_GPG_HOME" gpg "${GPG_DECRYPT_FLAGS[@]}" "$BACKUP_FILE"; then
            ui::error "Falha ao descriptografar. Verifique a chave privada informada."
            exit 1
        fi
    fi
    RESTORE_SOURCE="$TEMP_DECRYPTED"

elif [[ "$BACKUP_FILE" == *.enc ]]; then
    ui::step "${GRAY}[1/5]${NC} Descriptografando backup legado (AES-256)..."
    if [ -z "${WHATSAPP_BACKUP_PASSWORD:-}" ]; then
        printf "  ${CYAN}▸${NC} Senha do backup: "
        read -r -s WHATSAPP_BACKUP_PASSWORD
        echo ""
    fi

    if ! openssl enc -aes-256-cbc -d -pbkdf2 -in "$BACKUP_FILE" -out "$TEMP_DECRYPTED" -pass pass:"$WHATSAPP_BACKUP_PASSWORD" 2>/dev/null; then
        ui::error "Senha incorreta ou arquivo corrompido."
        exit 1
    fi
    RESTORE_SOURCE="$TEMP_DECRYPTED"

elif [[ "$BACKUP_FILE" == *.gz ]]; then
    RESTORE_SOURCE="$BACKUP_FILE"
else
    ui::error "Formato não reconhecido. Esperado: .gpg, .enc ou .gz"
    exit 1
fi

ui::step "${GRAY}[2/5]${NC} Descompactando banco de dados..."
if ! gunzip -c "$RESTORE_SOURCE" > "$TEMP_DB"; then
    ui::error "Falha ao descompactar o arquivo."
    exit 1
fi

if command -v sqlite3 >/dev/null 2>&1; then
    ui::step "${GRAY}[3/5]${NC} Verificando integridade do SQLite..."
    INTEGRITY_CHECK=$(sqlite3 "$TEMP_DB" "PRAGMA quick_check;" 2>&1 || echo "failed")
    if [ "$INTEGRITY_CHECK" != "ok" ]; then
        ui::error "Verificação de integridade falhou (${INTEGRITY_CHECK}). Arquivo corrompido!"
        exit 1
    fi
    ui::success "Integridade verificada (OK)"
else
    ui::info "${GRAY}[3/5]${NC} sqlite3 não instalado no host — pulando verificação prévia."
fi

if ! docker inspect "$CONTAINER_APP" >/dev/null 2>&1; then
    ui::error "Container '${CONTAINER_APP}' não encontrado. Suba os serviços com 'docker compose up -d' primeiro."
    exit 1
fi

ui::step "${GRAY}[4/5]${NC} Parando serviço e aplicando o banco restaurado..."
docker stop "$CONTAINER_APP" >/dev/null 2>&1 || true
docker run --rm --volumes-from "$CONTAINER_APP" alpine:latest \
    rm -f "${DB_PATH_IN_CONTAINER}-wal" "${DB_PATH_IN_CONTAINER}-shm" 2>/dev/null || true
docker cp "$TEMP_DB" "${CONTAINER_APP}:${DB_PATH_IN_CONTAINER}"

ui::step "${GRAY}[5/5]${NC} Reiniciando ${WHITE}${CONTAINER_APP}${NC}..."
docker start "$CONTAINER_APP" >/dev/null

echo ""
ui::box_start "Restauração Concluída" "$GREEN"
ui::box_line "${BGREEN}✔  Banco de dados restaurado com sucesso!${NC}"
ui::box_line "${GRAY}Chaves temporárias de descriptografia foram removidas da memória.${NC}"
ui::box_end "$GREEN"
echo ""
