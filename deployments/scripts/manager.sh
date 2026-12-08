#!/bin/bash

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
source "$BASE_DIR/libs/common.sh"
# shellcheck disable=SC1091
source "$BASE_DIR/libs/ui.sh"
# shellcheck disable=SC1091
source "$BASE_DIR/libs/local.sh"
# shellcheck disable=SC1091
source "$BASE_DIR/libs/cloud.sh"

trap 'ui::cursor_show' EXIT INT TERM

# Cached dashboard state (refreshed before entering menu so arrow navigation is instant)
DASH_LOCAL_COUNT="0"
DASH_LATEST="nenhum"
DASH_CLOUD_STATUS=""
DASH_GPG_STATUS=""

# Cached inventory arrays
INV_PATHS=()
INV_ORIGINS=()
INV_SIZES=()

# Picker working arrays (used by ui::pick_backup)
PICKER_PATHS=()
PICKER_ORIGINS=()
PICKER_SIZES=()

ctrl::refresh_dashboard() {
    DASH_LOCAL_COUNT=$(local::count_backups)

    local latest_rel
    if latest_rel=$(local::latest_file); then
        local meta fdate ftier
        meta=$(ui::format_backup_meta "$latest_rel")
        IFS='|' read -r fdate ftier <<< "$meta"
        DASH_LATEST="${fdate} (${ftier})"
    else
        DASH_LATEST="nenhum"
    fi

    local cloud_raw
    cloud_raw=$(cloud::check_health)
    if [[ "$cloud_raw" == online* ]]; then
        IFS='|' read -r _ count <<< "$cloud_raw"
        DASH_CLOUD_STATUS="${BGREEN}Conectada${NC} ${GRAY}(${count} arquivo(s) no S3)${NC}"
    elif [[ "$cloud_raw" == unconfigured* ]]; then
        DASH_CLOUD_STATUS="${GRAY}Não configurada (modo apenas local)${NC}"
    elif [[ "$cloud_raw" == container_stopped* ]]; then
        DASH_CLOUD_STATUS="${BYELLOW}Serviço parado${NC} ${GRAY}(chatnip-backup)${NC}"
    else
        DASH_CLOUD_STATUS="${BRED}Indisponível${NC} ${GRAY}(verifique credenciais ou rede)${NC}"
    fi

    local gpg_key_file
    if gpg_key_file=$(common::resolve_gpg_pub_key); then
        DASH_GPG_STATUS="${BGREEN}Ativa${NC} ${GRAY}(chave pública configurada)${NC}"
    else
        DASH_GPG_STATUS="${BRED}Não configurada${NC} ${GRAY}(gere uma chave antes de fazer backup)${NC}"
    fi
}

ctrl::render_dashboard() {
    ui::header "Gerenciador de Backups & Restauração"
    ui::dashboard_card "$DASH_LOCAL_COUNT" "$DASH_LATEST" "$DASH_CLOUD_STATUS" "$DASH_GPG_STATUS"
}

ctrl::load_inventory() {
    ui::header "Consultando Backups..."
    ui::info "Carregando backups locais e da nuvem..."

    declare -A map_size
    declare -A map_origin
    declare -A map_exists

    INV_PATHS=()
    INV_ORIGINS=()
    INV_SIZES=()

    local rel_path size_bytes size_fmt
    while IFS= read -r rel_path; do
        [ -z "$rel_path" ] && continue
        map_exists["$rel_path"]=1
        map_size["$rel_path"]=$(local::file_size "$BACKUP_DIR/$rel_path")
        map_origin["$rel_path"]="local"
    done < <(local::list_files)

    local health_raw
    health_raw=$(cloud::check_health)
    if [[ "$health_raw" == online* ]]; then
        while read -r rel_path size_bytes; do
            [ -z "$rel_path" ] && continue
            size_fmt=$(numfmt --to=iec --suffix=B "$size_bytes" 2>/dev/null || echo "${size_bytes}B")
            if [ -n "${map_exists[$rel_path]:-}" ]; then
                map_origin["$rel_path"]="synced"
            else
                map_exists["$rel_path"]=1
                map_size["$rel_path"]="$size_fmt"
                map_origin["$rel_path"]="cloud"
            fi
        done < <(cloud::list_files)
    fi

    local k
    while IFS= read -r k; do
        [ -z "$k" ] && continue
        INV_PATHS+=("$k")
        INV_ORIGINS+=("${map_origin[$k]}")
        INV_SIZES+=("${map_size[$k]}")
    done < <(for k in "${!map_exists[@]}"; do echo "$k"; done | sort -r)
}

ctrl::populate_picker() {
    local filter="${1:-all}"
    PICKER_PATHS=()
    PICKER_ORIGINS=()
    PICKER_SIZES=()

    local i
    for ((i = 0; i < ${#INV_PATHS[@]}; i++)); do
        if [ "$filter" = "all" ] || [ "${INV_ORIGINS[$i]}" = "$filter" ]; then
            PICKER_PATHS+=("${INV_PATHS[$i]}")
            PICKER_ORIGINS+=("${INV_ORIGINS[$i]}")
            PICKER_SIZES+=("${INV_SIZES[$i]}")
        fi
    done
}

ctrl::run_backup() {
    local tier_flag="$1"
    shift
    local extra_args=("$@")

    ui::header "Criando Backup"
    ui::step "Verificando serviço de backup..."
    common::docker_compose up -d "$CONTAINER_BACKUP" >/dev/null 2>&1 || true

    echo ""
    ui::step "Executando backup agora..."
    echo ""
    if common::docker_compose exec "$CONTAINER_BACKUP" /usr/local/bin/backup.sh --tier="$tier_flag" "${extra_args[@]}"; then
        echo ""
        ui::success "Backup concluído com sucesso!"
    else
        echo ""
        ui::error "O backup terminou com falhas ou avisos."
        ui::info "Consulte os logs com: ${WHITE}docker compose logs ${CONTAINER_BACKUP}${NC}"
    fi
    ui::wait
}

ctrl::backup_menu() {
    local items=(
        "Backup completo|Salva neste servidor e envia para a nuvem"
        "Backup rápido local|Salva apenas neste servidor (sem nuvem)"
        "Escolher frequência|Forçar cópia diária, semanal, mensal ou anual"
        "Voltar|Retornar ao menu principal"
    )

    if ! ui::menu "" "Criar Novo Backup" "${items[@]}"; then
        return
    fi

    case "$UI_MENU_RESULT" in
        0) ctrl::run_backup "auto" ;;
        1) ctrl::run_backup "daily" --local-only ;;
        2) ctrl::backup_advanced_menu ;;
        3) return ;;
    esac
}

ctrl::backup_advanced_menu() {
    local items=(
        "Diário|Salva na pasta de backups diários"
        "Semanal|Salva na pasta de backups semanais"
        "Mensal|Salva na pasta de backups mensais"
        "Anual|Salva na pasta de backups anuais"
        "Todas as frequências|Salva uma cópia em cada categoria"
        "Voltar|Retornar ao menu anterior"
    )

    if ! ui::menu "" "Frequência do Backup" "${items[@]}"; then
        return
    fi

    case "$UI_MENU_RESULT" in
        0) ctrl::run_backup "daily" ;;
        1) ctrl::run_backup "weekly" ;;
        2) ctrl::run_backup "monthly" ;;
        3) ctrl::run_backup "yearly" ;;
        4) ctrl::run_backup "all" ;;
        5) return ;;
    esac
}

ctrl::restore_flow() {
    ctrl::load_inventory
    ctrl::populate_picker "all"

    if [ ${#PICKER_PATHS[@]} -eq 0 ]; then
        ui::header "Restaurar Backup"
        ui::warn "Nenhum backup encontrado (nem local, nem na nuvem)."
        ui::info "Crie um backup primeiro pelo menu principal."
        ui::wait
        return
    fi

    if ! ui::pick_backup "Restaurar Backup" "Mais recente no topo • Cópias locais restauram mais rápido"; then
        return
    fi

    local chosen_path="${PICKER_PATHS[$UI_PICK_INDEX]}"
    local chosen_origin="${PICKER_ORIGINS[$UI_PICK_INDEX]}"

    if [ "$chosen_origin" = "local" ] || [ "$chosen_origin" = "synced" ]; then
        "$BASE_DIR/restore.sh" --source=local "$chosen_path"
    else
        "$BASE_DIR/restore.sh" --source=cloud "$chosen_path"
    fi

    ui::wait
}

ctrl::browse_backups() {
    ctrl::load_inventory
    ctrl::populate_picker "all"

    if [ ${#PICKER_PATHS[@]} -eq 0 ]; then
        ui::header "Backups Disponíveis"
        ui::warn "Nenhum backup encontrado ainda."
        ui::wait
        return
    fi

    while true; do
        if ! ui::pick_backup "Backups Disponíveis" "Selecione um backup para ver ações"; then
            return
        fi

        local chosen_path="${PICKER_PATHS[$UI_PICK_INDEX]}"
        local chosen_origin="${PICKER_ORIGINS[$UI_PICK_INDEX]}"
        local chosen_size="${PICKER_SIZES[$UI_PICK_INDEX]}"
        local meta fdate ftier
        meta=$(ui::format_backup_meta "$chosen_path")
        IFS='|' read -r fdate ftier <<< "$meta"

        local actions=()
        actions+=("Restaurar este backup|Recupera o banco de dados a partir desta cópia")
        if [ "$chosen_origin" = "cloud" ]; then
            actions+=("Baixar para este servidor|Salva localmente para restauração rápida futura")
        elif [ "$chosen_origin" = "local" ]; then
            actions+=("Enviar para a nuvem|Faz upload desta cópia para o S3")
        fi
        actions+=("Voltar para a lista|Escolher outro backup")

        ctrl::_render_selected_header() {
            ui::header "Ações do Backup"
            ui::box_start "Detalhes" "$GRAY"
            ui::box_line "${GRAY}Data:${NC}    ${WHITE}${fdate}${NC}  ${GRAY}(${ftier} • ${chosen_size})${NC}"
            ui::box_line "${GRAY}Arquivo:${NC} ${DIM}${chosen_path}${NC}"
            ui::box_end "$GRAY"
            echo ""
        }

        if ! ui::menu "ctrl::_render_selected_header" "O que deseja fazer?" "${actions[@]}"; then
            continue
        fi

        if [ "$UI_MENU_RESULT" -eq 0 ]; then
            if [ "$chosen_origin" = "cloud" ]; then
                "$BASE_DIR/restore.sh" --source=cloud "$chosen_path"
            else
                "$BASE_DIR/restore.sh" --source=local "$chosen_path"
            fi
            ui::wait
            return
        elif [ "$UI_MENU_RESULT" -eq 1 ] && [ "$chosen_origin" = "cloud" ]; then
            ui::header "Baixando da Nuvem"
            ui::step "Baixando ${WHITE}${chosen_path}${NC}..."
            if cloud::download_file "$chosen_path" "$BACKUP_DIR"; then
                ui::success "Backup salvo localmente! Futuras restaurações serão imediatas."
                ctrl::load_inventory
                ctrl::populate_picker "all"
            else
                ui::error "Não foi possível baixar o arquivo da nuvem."
            fi
            ui::wait
        elif [ "$UI_MENU_RESULT" -eq 1 ] && [ "$chosen_origin" = "local" ]; then
            ui::header "Enviando para a Nuvem"
            ui::step "Enviando ${WHITE}${chosen_path}${NC} para o S3..."
            if cloud::upload_file "$BACKUP_DIR/$chosen_path" "$chosen_path"; then
                ui::success "Enviado para a nuvem com sucesso!"
                ctrl::load_inventory
                ctrl::populate_picker "all"
            else
                ui::error "Falha ao enviar para a nuvem. Verifique a conexão S3."
            fi
            ui::wait
        fi
    done
}

ctrl::sync_menu() {
    while true; do
        local items=(
            "Baixar da nuvem para cá|Mantém cópia local para restauração rápida"
            "Enviar backup local à nuvem|Envia uma cópia específica para o S3"
            "Enviar todos os pendentes|Sincroniza tudo que está apenas neste servidor"
            "Voltar|Retornar ao menu principal"
        )

        if ! ui::menu "" "Sincronizar Local ↔ Nuvem" "${items[@]}"; then
            return
        fi

        case "$UI_MENU_RESULT" in
            0)
                ctrl::load_inventory
                ctrl::populate_picker "cloud"
                if [ ${#PICKER_PATHS[@]} -eq 0 ]; then
                    ui::header "Baixar da Nuvem"
                    ui::info "Todos os backups da nuvem já estão disponíveis localmente."
                    ui::wait
                    continue
                fi
                if ui::pick_backup "Baixar da Nuvem" "Escolha o backup para salvar neste servidor"; then
                    local fname="${PICKER_PATHS[$UI_PICK_INDEX]}"
                    ui::header "Baixando da Nuvem"
                    ui::step "Baixando ${WHITE}${fname}${NC}..."
                    if cloud::download_file "$fname" "$BACKUP_DIR"; then
                        ui::success "Salvo localmente! Pronto para restauração rápida."
                    else
                        ui::error "Não foi possível baixar ${fname} da nuvem."
                    fi
                    ui::wait
                fi
                ;;
            1)
                ctrl::load_inventory
                ctrl::populate_picker "local"
                if [ ${#PICKER_PATHS[@]} -eq 0 ]; then
                    ui::header "Enviar para a Nuvem"
                    ui::info "Todos os backups locais já estão sincronizados na nuvem."
                    ui::wait
                    continue
                fi
                if ui::pick_backup "Enviar para a Nuvem" "Escolha o backup local para enviar ao S3"; then
                    local fname="${PICKER_PATHS[$UI_PICK_INDEX]}"
                    ui::header "Enviando para a Nuvem"
                    ui::step "Enviando ${WHITE}${fname}${NC}..."
                    if cloud::upload_file "$BACKUP_DIR/$fname" "$fname"; then
                        ui::success "Enviado com sucesso para a nuvem!"
                    else
                        ui::error "Falha ao enviar ${fname} para a nuvem."
                    fi
                    ui::wait
                fi
                ;;
            2)
                ctrl::load_inventory
                ctrl::populate_picker "local"
                ui::header "Sincronização em Lote"
                if [ ${#PICKER_PATHS[@]} -eq 0 ]; then
                    ui::success "Tudo em dia! Nenhum backup local pendente de envio."
                    ui::wait
                    continue
                fi
                ui::info "Encontrados ${WHITE}${#PICKER_PATHS[@]}${NC} backup(s) apenas locais."
                echo ""
                if ui::confirm "Deseja enviar todos para a nuvem agora?" true; then
                    echo ""
                    local uploaded=0 failed=0 fname
                    for fname in "${PICKER_PATHS[@]}"; do
                        ui::step "Enviando ${fname}..."
                        if cloud::upload_file "$BACKUP_DIR/$fname" "$fname"; then
                            ((uploaded++))
                        else
                            ui::error "Falha ao enviar ${fname}"
                            ((failed++))
                        fi
                    done
                    echo ""
                    ui::success "Concluído: ${uploaded} enviado(s), ${failed} falha(s)."
                fi
                ui::wait
                ;;
            3) return ;;
        esac
    done
}

ctrl::security_key() {
    ui::header "Chave de Segurança"
    "$BASE_DIR/generate-gpg-keys.sh"
    ui::wait
}

# Main loop
while true; do
    ctrl::refresh_dashboard

    MAIN_ITEMS=(
        "Fazer backup agora|Cria uma cópia segura do banco de dados"
        "Restaurar um backup|Recupera dados usando cópia local rápida ou nuvem"
        "Ver backups disponíveis|Explorar, baixar ou enviar cópias salvas"
        "Sincronizar com a nuvem|Baixar para acesso rápido ou enviar pendentes"
        "Chave de segurança|Gerar ou substituir a chave de criptografia"
        "Sair|Encerrar o gerenciador"
    )

    if ! ui::menu "ctrl::render_dashboard" "O que você deseja fazer?" "${MAIN_ITEMS[@]}"; then
        ui::header "Até logo!"
        exit 0
    fi

    case "$UI_MENU_RESULT" in
        0) ctrl::backup_menu ;;
        1) ctrl::restore_flow ;;
        2) ctrl::browse_backups ;;
        3) ctrl::sync_menu ;;
        4) ctrl::security_key ;;
        5) ui::cursor_show; exit 0 ;;
    esac
done
