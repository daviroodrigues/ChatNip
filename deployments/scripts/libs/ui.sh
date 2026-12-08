#!/bin/bash

# ==============================================================================
#  ChatNip TUI Library — Pure Bash + ANSI Box Drawing & Arrow-Key Navigation
# ==============================================================================

if [ -t 1 ] || [ -n "${FORCE_COLOR:-}" ]; then
    BOLD=$'\033[1m'
    DIM=$'\033[2m'
    ITALIC=$'\033[3m'
    REVERSE=$'\033[7m'
    NC=$'\033[0m'

    RED=$'\033[0;31m'
    BRED=$'\033[1;31m'
    GREEN=$'\033[0;32m'
    BGREEN=$'\033[1;32m'
    YELLOW=$'\033[0;33m'
    BYELLOW=$'\033[1;33m'
    BLUE=$'\033[0;34m'
    BBLUE=$'\033[1;34m'
    CYAN=$'\033[0;36m'
    BCYAN=$'\033[1;36m'
    WHITE=$'\033[1;37m'
    GRAY=$'\033[0;90m'
    BG_SELECT=$'\033[48;5;24m'
    FG_SELECT=$'\033[1;97m'
else
    BOLD='' DIM='' ITALIC='' REVERSE='' NC=''
    RED='' BRED='' GREEN='' BGREEN='' YELLOW='' BYELLOW=''
    BLUE='' BBLUE='' CYAN='' BCYAN='' WHITE='' GRAY=''
    BG_SELECT='' FG_SELECT=''
fi

UI_WIDTH=84

ui::cursor_hide() { if [ -t 1 ]; then printf '\033[?25l'; fi; }
ui::cursor_show() { if [ -t 1 ]; then printf '\033[?25h'; fi; }

ui::_repeat() {
    local char="$1"
    local count="$2"
    [ "$count" -le 0 ] && return 0
    local i
    for ((i = 0; i < count; i++)); do
        printf '%s' "$char"
    done
}

ui::_visible_len() {
    local stripped
    stripped=$(printf '%b' "$1" | sed $'s/\033\\[[0-9;]*[a-zA-Z]//g')
    printf '%d' "${#stripped}"
}

ui::header() {
    local subtitle="${1:-Gerenciador de Backups & Restauração}"
    if [ -t 1 ]; then
        clear 2>/dev/null || printf '\033[2J\033[H'
    fi
    local inner=$(( UI_WIDTH - 2 ))
    local line
    line=$(ui::_repeat "─" "$inner")
    local content="  ◆ CHATNIP │ ${subtitle}"
    local vlen=${#content}
    local pad=$(( inner - vlen ))
    [ "$pad" -lt 0 ] && pad=0

    echo ""
    printf "  ${CYAN}╭%s╮${NC}\n" "$line"
    printf "  ${CYAN}│${NC}  ${BCYAN}◆${NC} ${WHITE}CHATNIP${NC} ${GRAY}│${NC} ${DIM}%s${NC}%*s${CYAN}│${NC}\n" "$subtitle" "$pad" ""
    printf "  ${CYAN}╰%s╯${NC}\n" "$line"
    echo ""
}

ui::section_title() {
    local title="$1"
    local hint="${2:-}"
    printf "  ${WHITE}%s${NC}" "$title"
    if [ -n "$hint" ]; then
        printf "  ${GRAY}%s${NC}" "$hint"
    fi
    echo ""
    printf "  ${GRAY}%s${NC}\n" "$(ui::_repeat "─" "$((UI_WIDTH - 2))")"
}

ui::box_start() {
    local title="${1:-}"
    local color="${2:-$GRAY}"
    local inner=$(( UI_WIDTH - 2 ))
    if [ -n "$title" ]; then
        local tlen=${#title}
        local rem=$(( inner - tlen - 3 ))
        [ "$rem" -lt 1 ] && rem=1
        printf "  %b╭─ %b%s%b %s╮%b\n" "$color" "$WHITE" "$title" "$color" "$(ui::_repeat "─" "$rem")" "$NC"
    else
        printf "  %b╭%s╮%b\n" "$color" "$(ui::_repeat "─" "$inner")" "$NC"
    fi
}

ui::box_line() {
    local content="$1"
    local color="${2:-$GRAY}"
    local inner=$(( UI_WIDTH - 4 ))
    local vlen
    vlen=$(ui::_visible_len "$content")
    local pad=$(( inner - vlen ))
    [ "$pad" -lt 0 ] && pad=0
    printf "  %b│%b %b%*s %b│%b\n" "$color" "$NC" "$content" "$pad" "" "$color" "$NC"
}

ui::box_sep() {
    local color="${1:-$GRAY}"
    local inner=$(( UI_WIDTH - 2 ))
    printf "  %b├%s┤%b\n" "$color" "$(ui::_repeat "─" "$inner")" "$NC"
}

ui::box_end() {
    local color="${1:-$GRAY}"
    local inner=$(( UI_WIDTH - 2 ))
    printf "  %b╰%s╯%b\n" "$color" "$(ui::_repeat "─" "$inner")" "$NC"
}

ui::dashboard_card() {
    local local_count="$1"
    local latest_label="$2"
    local cloud_status="$3"
    local gpg_status="$4"

    ui::box_start "Visão Geral" "$GRAY"
    ui::box_line "${CYAN}●${NC} ${BOLD}Neste servidor:${NC}  ${WHITE}${local_count}${NC} backup(s)  ${GRAY}•  Mais recente: ${latest_label}${NC}"
    ui::box_line "${BLUE}●${NC} ${BOLD}Nuvem (S3):${NC}      ${cloud_status}"
    ui::box_line "${GREEN}●${NC} ${BOLD}Criptografia:${NC}    ${gpg_status}"
    ui::box_end "$GRAY"
    echo ""
}

ui::footer_hint() {
    local hint="$1"
    echo ""
    printf "  ${GRAY}%s${NC}\n" "$hint"
}

ui::success() { printf "  ${BGREEN}✔${NC}  %b\n" "$1"; }
ui::error()   { printf "  ${BRED}✖${NC}  %b\n" "$1"; }
ui::info()    { printf "  ${BCYAN}ℹ${NC}  %b\n" "$1"; }
ui::warn()    { printf "  ${BYELLOW}▲${NC}  %b\n" "$1"; }
ui::step()    { printf "  ${CYAN}▸${NC}  %b\n" "$1"; }

ui::wait() {
    echo ""
    printf "  ${GRAY}Pressione ${WHITE}Enter${GRAY} para continuar...${NC}"
    read -r
}

# Read a single keypress, normalizing arrow keys and special keys
ui::_read_key() {
    local key rest
    IFS= read -rsn1 key || { echo "EOF"; return; }
    if [ "$key" = $'\x1b' ]; then
        IFS= read -rsn2 -t 0.05 rest || true
        case "$rest" in
            '[A') echo "UP" ;;
            '[B') echo "DOWN" ;;
            '[5') IFS= read -rsn1 -t 0.05 _ || true; echo "PGUP" ;;
            '[6') IFS= read -rsn1 -t 0.05 _ || true; echo "PGDN" ;;
            *)    echo "ESC" ;;
        esac
    elif [ "$key" = "" ]; then
        echo "ENTER"
    else
        echo "$key"
    fi
}

# Interactive arrow-key menu.
# Usage: ui::menu <header_fn_or_empty> <title> <item1> <item2> ...
# Each item can be "Label|Description" or just "Label".
# Sets global UI_MENU_RESULT to 0-based index, or -1 if cancelled (Esc/q).
UI_MENU_RESULT=-1
ui::menu() {
    local render_top="$1"
    local title="$2"
    shift 2
    local items=("$@")
    local count=${#items[@]}
    local selected=0

    # Non-interactive fallback
    if [ ! -t 0 ] || [ ! -t 1 ]; then
        [ -n "$render_top" ] && "$render_top"
        ui::section_title "$title"
        local i label desc
        for ((i = 0; i < count; i++)); do
            IFS='|' read -r label desc <<< "${items[$i]}"
            printf "  [%d] %s" "$((i + 1))" "$label"
            [ -n "$desc" ] && printf " — %s" "$desc"
            echo ""
        done
        read -r -p "> " ans
        if [[ "$ans" =~ ^[0-9]+$ ]] && [ "$ans" -ge 1 ] && [ "$ans" -le "$count" ]; then
            UI_MENU_RESULT=$((ans - 1))
            return 0
        fi
        UI_MENU_RESULT=-1
        return 1
    fi

    ui::cursor_hide
    trap 'ui::cursor_show' RETURN

    while true; do
        if [ -n "$render_top" ]; then
            "$render_top"
        else
            ui::header
        fi

        ui::section_title "$title"
        echo ""

        local i label desc num
        for ((i = 0; i < count; i++)); do
            IFS='|' read -r label desc <<< "${items[$i]}"
            num=$((i + 1))
            if [ "$i" -eq "$selected" ]; then
                printf "  ${BCYAN}❯${NC} ${BG_SELECT}${FG_SELECT} %d. %-30s ${NC}" "$num" "$label"
                if [ -n "$desc" ]; then
                    printf "  ${CYAN}%s${NC}" "$desc"
                fi
                echo ""
            else
                printf "    ${GRAY}%d.${NC} ${WHITE}%-30s${NC}" "$num" "$label"
                if [ -n "$desc" ]; then
                    printf "  ${GRAY}%s${NC}" "$desc"
                fi
                echo ""
            fi
        done

        ui::footer_hint "↑/↓ Navegar   •   1-${count} Atalho   •   Enter Selecionar   •   q/Esc Voltar"

        local key
        key=$(ui::_read_key)
        case "$key" in
            UP|k|K)
                selected=$(( (selected - 1 + count) % count ))
                ;;
            DOWN|j|J)
                selected=$(( (selected + 1) % count ))
                ;;
            ENTER)
                UI_MENU_RESULT=$selected
                return 0
                ;;
            ESC|q|Q|EOF)
                UI_MENU_RESULT=-1
                return 1
                ;;
            [1-9])
                if [ "$key" -le "$count" ]; then
                    UI_MENU_RESULT=$((key - 1))
                    return 0
                fi
                ;;
        esac
    done
}

# Format a backup relative path into friendly metadata:
# Prints: "<friendly_date>|<tier_label>"
ui::format_backup_meta() {
    local rel_path="$1"
    local tier="${rel_path%%/*}"
    local fname
    fname=$(basename "$rel_path")

    local tier_label="Backup"
    case "$tier" in
        daily)   tier_label="Diário" ;;
        weekly)  tier_label="Semanal" ;;
        monthly) tier_label="Mensal" ;;
        yearly)  tier_label="Anual" ;;
    esac

    local friendly_date="$fname"
    if [[ "$fname" =~ ([0-9]{4})-([0-9]{2})-([0-9]{2})_([0-9]{2})-([0-9]{2})-([0-9]{2}) ]]; then
        friendly_date="${BASH_REMATCH[3]}/${BASH_REMATCH[2]}/${BASH_REMATCH[1]} às ${BASH_REMATCH[4]}:${BASH_REMATCH[5]}"
    elif [[ "$fname" =~ ([0-9]{4})-([0-9]{2})-([0-9]{2}) ]]; then
        friendly_date="${BASH_REMATCH[3]}/${BASH_REMATCH[2]}/${BASH_REMATCH[1]}"
    fi

    echo "${friendly_date}|${tier_label}"
}

# Interactive scrollable backup picker.
# Expects arrays passed by name via globals:
#   PICKER_PATHS  (relative paths)
#   PICKER_ORIGINS ("local" | "synced" | "cloud")
#   PICKER_SIZES   (human readable sizes)
# Usage: ui::pick_backup <title> <subtitle>
# Sets global UI_PICK_INDEX to 0-based index, or -1 if cancelled.
UI_PICK_INDEX=-1
ui::pick_backup() {
    local title="$1"
    local subtitle="${2:-Escolha um backup usando as setas}"
    local count=${#PICKER_PATHS[@]}

    if [ "$count" -eq 0 ]; then
        UI_PICK_INDEX=-1
        return 1
    fi

    local selected=0
    local page_size=10
    local offset=0

    ui::cursor_hide
    trap 'ui::cursor_show' RETURN

    while true; do
        ui::header "$title"
        ui::section_title "$title" "$subtitle"
        echo ""

        printf "    ${GRAY}%-20s %-10s %-20s %-10s${NC}\n" "Data" "Tipo" "Disponibilidade" "Tamanho"
        printf "    ${GRAY}%s${NC}\n" "$(ui::_repeat "─" "$((UI_WIDTH - 6))")"

        if [ "$selected" -lt "$offset" ]; then
            offset=$selected
        elif [ "$selected" -ge $((offset + page_size)) ]; then
            offset=$((selected - page_size + 1))
        fi

        local end=$((offset + page_size))
        [ "$end" -gt "$count" ] && end=$count

        if [ "$offset" -gt 0 ]; then
            printf "    ${GRAY}▲ mais %d acima${NC}\n" "$offset"
        fi

        local i meta fdate ftier origin badge badge_plain size
        for ((i = offset; i < end; i++)); do
            meta=$(ui::format_backup_meta "${PICKER_PATHS[$i]}")
            IFS='|' read -r fdate ftier <<< "$meta"
            origin="${PICKER_ORIGINS[$i]}"
            size="${PICKER_SIZES[$i]}"

            case "$origin" in
                synced)
                    badge="${GREEN}⚡ Local + Nuvem${NC}"
                    badge_plain="⚡ Local + Nuvem"
                    ;;
                local)
                    badge="${YELLOW}⚡ Apenas Local${NC}"
                    badge_plain="⚡ Apenas Local"
                    ;;
                cloud)
                    badge="${BLUE}☁  Somente Nuvem${NC}"
                    badge_plain="☁  Somente Nuvem"
                    ;;
                *)
                    badge="${GRAY}Desconhecido${NC}"
                    badge_plain="Desconhecido"
                    ;;
            esac

            local pad=$(( 19 - ${#badge_plain} ))
            [ "$pad" -lt 1 ] && pad=1

            if [ "$i" -eq "$selected" ]; then
                printf "  ${BCYAN}❯${NC} ${BG_SELECT}${FG_SELECT} %-20s %-10s %-19s %-9s ${NC}\n" \
                    "$fdate" "$ftier" "$badge_plain" "$size"
            else
                printf "    ${WHITE}%-20s${NC} ${GRAY}%-10s${NC} %b%*s ${DIM}%-9s${NC}\n" \
                    "$fdate" "$ftier" "$badge" "$pad" "" "$size"
            fi
        done

        if [ "$end" -lt "$count" ]; then
            printf "    ${GRAY}▼ mais %d abaixo${NC}\n" "$((count - end))"
        fi

        echo ""
        local sel_path="${PICKER_PATHS[$selected]}"
        local sel_origin="${PICKER_ORIGINS[$selected]}"
        local speed_hint
        if [ "$sel_origin" = "cloud" ]; then
            speed_hint="${BLUE}Será baixado da nuvem (S3) antes de usar${NC}"
        else
            speed_hint="${GREEN}Já está neste servidor — uso imediato e mais rápido${NC}"
        fi

        ui::box_start "Selecionado ($((selected + 1))/${count})" "$GRAY"
        ui::box_line "${GRAY}Arquivo:${NC} ${WHITE}${sel_path}${NC}"
        ui::box_line "${GRAY}Status:${NC}  ${speed_hint}"
        ui::box_end "$GRAY"

        ui::footer_hint "↑/↓ Navegar   •   Enter Selecionar   •   q/Esc Voltar"

        local key
        key=$(ui::_read_key)
        case "$key" in
            UP|k|K)
                selected=$(( (selected - 1 + count) % count ))
                ;;
            DOWN|j|J)
                selected=$(( (selected + 1) % count ))
                ;;
            PGUP)
                selected=$((selected - page_size))
                [ "$selected" -lt 0 ] && selected=0
                ;;
            PGDN)
                selected=$((selected + page_size))
                [ "$selected" -ge "$count" ] && selected=$((count - 1))
                ;;
            ENTER)
                UI_PICK_INDEX=$selected
                return 0
                ;;
            ESC|q|Q|EOF)
                UI_PICK_INDEX=-1
                return 1
                ;;
        esac
    done
}

# Friendly Yes/No confirmation using arrow keys (defaults to No for safety)
ui::confirm() {
    local question="$1"
    local default_yes="${2:-false}"
    local choice=1
    [ "$default_yes" = true ] && choice=0

    if [ ! -t 0 ] || [ ! -t 1 ]; then
        read -r -p "$question [s/N]: " ans
        [[ "$ans" =~ ^[SsYy]$ ]]
        return $?
    fi

    ui::cursor_hide
    trap 'ui::cursor_show' RETURN

    printf "  ${BYELLOW}?${NC}  ${WHITE}%s${NC}\n" "$question"
    while true; do
        printf "\r     "
        if [ "$choice" -eq 0 ]; then
            printf "${BG_SELECT}${FG_SELECT}  Sim  ${NC}    ${GRAY}  Não  ${NC}"
        else
            printf "${GRAY}  Sim  ${NC}    ${BG_SELECT}${FG_SELECT}  Não  ${NC}"
        fi
        printf "   ${GRAY}(←/→ ou s/n, Enter)${NC}   "

        local key
        IFS= read -rsn1 key || return 1
        if [ "$key" = $'\x1b' ]; then
            local rest
            IFS= read -rsn2 -t 0.05 rest || true
            case "$rest" in
                '[C'|'[D') choice=$(( 1 - choice )) ;;
                *) echo ""; return 1 ;;
            esac
        elif [ "$key" = "" ]; then
            echo ""
            [ "$choice" -eq 0 ] && return 0 || return 1
        elif [[ "$key" =~ ^[SsYy]$ ]]; then
            echo ""
            return 0
        elif [[ "$key" =~ ^[NnQq]$ ]]; then
            echo ""
            return 1
        fi
    done
}
