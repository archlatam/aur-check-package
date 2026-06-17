#!/usr/bin/env bash
#
# notify.sh - Notifica sobre fallos de aur-check.service
# Llamado por notify-infection.service via OnFailure=
#
# Uso: notify.sh <unidad-que-fallo>
#   (systemd lo invoca con %n, ej: notify.sh aur-check.service)

set -euo pipefail

FAILED_UNIT="${1:-aur-check.service}"

# ntfy topic - cambiar por el propio (o usar self-hosted: https://ntfy.miserver.com/topic)
NTFY_URL="${NTFY_URL:-https://ntfy.sh/helix-aur-check}"

# ---------------------------------------------------------------------------
# Extraer exit code real del journal de la última corrida de la unidad
# ---------------------------------------------------------------------------
get_exit_code() {
    journalctl -u "$FAILED_UNIT" -n 50 --no-pager 2>/dev/null \
        | grep -oP 'with exit code \K[0-9]+' \
        | tail -1
}

# Extraer la línea RESULT del propio output del script (más confiable que el exit code crudo)
get_result_line() {
    journalctl -u "$FAILED_UNIT" -n 100 --no-pager 2>/dev/null \
        | grep -E 'RESULT:' \
        | tail -1 \
        | sed 's/^.*RESULT:/RESULT:/'
}

EXIT_CODE=$(get_exit_code || echo "unknown")
RESULT_LINE=$(get_result_line || echo "")

# ---------------------------------------------------------------------------
# Clasificar severidad
# ---------------------------------------------------------------------------
case "$EXIT_CODE" in
    2)
        PRIORITY="urgent"
        TAGS="rotating_light,skull"
        TITLE="🚨 AUR Check: INFECCIÓN DETECTADA"
        ;;
    1)
        PRIORITY="default"
        TAGS="warning"
        TITLE="⚠️ AUR Check: Warnings"
        ;;
    *)
        PRIORITY="high"
        TAGS="question"
        TITLE="❓ AUR Check: Fallo desconocido (exit=$EXIT_CODE)"
        ;;
esac

HOST=$(hostname)
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

BODY="Host: ${HOST}
Hora: ${TIMESTAMP}
Unidad: ${FAILED_UNIT}
Exit code: ${EXIT_CODE}
${RESULT_LINE}

Revisar: journalctl -u ${FAILED_UNIT} -n 100"

# ---------------------------------------------------------------------------
# Enviar notificación
# ---------------------------------------------------------------------------
curl -fsS \
    -H "Title: ${TITLE}" \
    -H "Priority: ${PRIORITY}" \
    -H "Tags: ${TAGS}" \
    -d "$BODY" \
    "$NTFY_URL" >/dev/null 2>&1 || {
        # Si ntfy falla, al menos dejarlo en el journal del propio notify-infection.service
        echo "ERROR: no se pudo enviar notificacion ntfy a $NTFY_URL" >&2
        echo "$TITLE" >&2
        echo "$BODY" >&2
        exit 1
    }

echo "Notificacion enviada: $TITLE"
