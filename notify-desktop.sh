#!/usr/bin/env bash
#
# notify-desktop.sh - Notificacion popup en Hyprland del resultado del chequeo AUR
# Pensado para ser llamado AL FINAL de ExecStart en aur-check.service,
# independientemente de si el chequeo salio limpio o no.
#
# Uso: notify-desktop.sh <exit_code_del_chequeo>

set -uo pipefail
# (sin -e: si algo de esto falla, no queremos que tire abajo el chequeo principal)

CHECK_EXIT_CODE="${1:-0}"
TARGET_USER="m4teo"

# ---------------------------------------------------------------------------
# Encontrar el bus de sesion grafica del usuario objetivo
# ---------------------------------------------------------------------------
USER_UID=$(id -u "$TARGET_USER" 2>/dev/null) || {
    echo "notify-desktop: usuario $TARGET_USER no encontrado" >&2
    exit 0
}

RUNTIME_DIR="/run/user/${USER_UID}"
BUS_ADDRESS="unix:path=${RUNTIME_DIR}/bus"

if [[ ! -S "${RUNTIME_DIR}/bus" ]]; then
    echo "notify-desktop: no hay sesion grafica activa para $TARGET_USER (sin bus en ${RUNTIME_DIR}/bus)" >&2
    exit 0
fi

# ---------------------------------------------------------------------------
# Armar mensaje segun resultado
# ---------------------------------------------------------------------------
case "$CHECK_EXIT_CODE" in
    0)
        TITLE="✅ AUR Check: Sistema limpio"
        BODY="No se encontraron paquetes infectados ni indicadores de compromiso."
        URGENCY="low"
        ICON="security-high"
        SOUND="/usr/share/sounds/freedesktop/stereo/complete.oga"
        ;;
    1)
        TITLE="⚠️ AUR Check: Warnings"
        BODY="El chequeo encontro advertencias. Revisar: journalctl -u aur-check.service"
        URGENCY="normal"
        ICON="security-medium"
        SOUND="/usr/share/sounds/freedesktop/stereo/dialog-warning.oga"
        ;;
    2)
        TITLE="🚨 AUR Check: INFECCION DETECTADA"
        BODY="Se encontraron indicadores de compromiso. Revisar: journalctl -u aur-check.service"
        URGENCY="critical"
        ICON="security-low"
        SOUND="/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
        ;;
    *)
        TITLE="❓ AUR Check: Resultado desconocido"
        BODY="Exit code inesperado: ${CHECK_EXIT_CODE}. Revisar: journalctl -u aur-check.service"
        URGENCY="normal"
        ICON="dialog-question"
        SOUND="/usr/share/sounds/freedesktop/stereo/dialog-warning.oga"
        ;;
esac

# ---------------------------------------------------------------------------
# Enviar notificacion como el usuario objetivo, con su bus de sesion
# ---------------------------------------------------------------------------
sudo -u "$TARGET_USER" \
    DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" \
    XDG_RUNTIME_DIR="$RUNTIME_DIR" \
    notify-send \
        --urgency="$URGENCY" \
        --icon="$ICON" \
        --app-name="AUR Check" \
        "$TITLE" \
        "$BODY" \
    && echo "notify-desktop: popup enviado a $TARGET_USER (exit=$CHECK_EXIT_CODE)" \
    || echo "notify-desktop: fallo el notify-send (¿daemon de notificaciones caido?)" >&2

# ---------------------------------------------------------------------------
# Reproducir sonido segun resultado, en el server de audio del usuario objetivo
# ---------------------------------------------------------------------------
if [[ -f "$SOUND" ]]; then
    sudo -u "$TARGET_USER" \
        XDG_RUNTIME_DIR="$RUNTIME_DIR" \
        PULSE_SERVER="unix:${RUNTIME_DIR}/pulse/native" \
        paplay "$SOUND" \
        || echo "notify-desktop: fallo la reproduccion de sonido ($SOUND)" >&2
else
    echo "notify-desktop: sonido no encontrado: $SOUND" >&2
fi
