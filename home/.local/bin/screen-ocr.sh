#!/bin/bash
# Screen region OCR: select an area, extract text with Tesseract, copy to clipboard.
#
# Usage:
#   screen-ocr.sh        capture selection, OCR with current language, copy result
#   screen-ocr.sh next   cycle to the next OCR language
#   screen-ocr.sh get    print the current OCR language

set -u

# Single-instance guard: ignore re-triggers while an OCR run is already active.
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/screen-ocr.lock"
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    exit 0
fi

# osd is Tesseract's orientation/script model, not a text language, so it is excluded.
LANGS=("eng+tur" "eng" "tur")
STATE_FILE="${XDG_CACHE_HOME:-$HOME/.cache}/screen-ocr-lang"

NOTIFY_APP="OCR"
NOTIFY_ICON_OK="edit-copy"
NOTIFY_ICON_ERR="dialog-warning"
NOTIFY_ICON_LANG="accessories-character-map"
NOTIFY_ID_RESULT="564"
NOTIFY_ID_LANG="563"
SYNC_RESULT="ocr"
SYNC_LANG="ocr-language"

current_lang() {
    local lang="" l
    if [[ -r "$STATE_FILE" ]]; then
        read -r lang < "$STATE_FILE" || true
    fi
    for l in "${LANGS[@]}"; do
        if [[ "$l" == "$lang" ]]; then
            printf '%s\n' "$lang"
            return 0
        fi
    done
    printf '%s\n' "${LANGS[0]}"
}

cycle_lang() {
    local cur next i list
    cur="$(current_lang)"
    next="${LANGS[0]}"

    for i in "${!LANGS[@]}"; do
        if [[ "${LANGS[i]}" == "$cur" ]]; then
            next="${LANGS[(i + 1) % ${#LANGS[@]}]}"
            break
        fi
    done

    mkdir -p "$(dirname "$STATE_FILE")"
    printf '%s\n' "$next" > "$STATE_FILE"

    printf -v list '%s  ·  ' "${LANGS[@]}"
    list="${list%  ·  }"

    notify-send -a "$NOTIFY_APP" "Language: $next" "$list" -i "$NOTIFY_ICON_LANG" \
        -r "$NOTIFY_ID_LANG" -u low \
        -h "string:x-canonical-private-synchronous:$SYNC_LANG"
}

notify_error() {
    notify-send -a "$NOTIFY_APP" "OCR" "$1" -i "$NOTIFY_ICON_ERR" \
        -r "$NOTIFY_ID_RESULT" -u normal \
        -h "string:x-canonical-private-synchronous:$SYNC_RESULT"
}

run_ocr() {
    local dep lang sel output preview count

    for dep in grim slurp tesseract wl-copy notify-send; do
        if ! command -v "$dep" >/dev/null 2>&1; then
            notify_error "Missing dependency: $dep"
            return 1
        fi
    done

    lang="$(current_lang)"

    if command -v myslurp.sh >/dev/null 2>&1; then
        sel="$(myslurp.sh)" || return 0
    else
        sel="$(slurp)" || return 0
    fi

    # Selection cancelled.
    [[ -z "$sel" ]] && return 0

    output="$(grim -g "$sel" - 2>/dev/null | tesseract stdin stdout -l "$lang" --psm 6 2>/dev/null)"
    output="$(printf '%s' "$output" | sed -e 's/[[:space:]]*$//')"

    if [[ -z "${output//[[:space:]]/}" ]]; then
        notify_error "No text found in selection ($lang)"
        return 1
    fi

    printf '%s\n' "$output" | wl-copy

    count="${#output}"
    preview="$(printf '%s' "$output" | tr '\n' ' ' | sed -e 's/  */ /g')"
    if (( ${#preview} > 80 )); then
        preview="${preview:0:77}..."
    fi

    notify-send -a "$NOTIFY_APP" "Copied $count chars ($lang)" "$preview" \
        -i "$NOTIFY_ICON_OK" -r "$NOTIFY_ID_RESULT" -u low \
        -h "string:x-canonical-private-synchronous:$SYNC_RESULT"
}

case "${1:-}" in
    "" | run) run_ocr ;;
    next | cycle) cycle_lang ;;
    get) current_lang ;;
    *)
        echo "Usage: ${0##*/} [next|get]" >&2
        exit 2
        ;;
esac
