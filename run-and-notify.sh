#!/usr/bin/env bash
#
# run-and-notify.sh - Wrapper para aur_check-v2.sh
#
# Corre el chequeo, captura su exit code real, dispara notificacion
# de escritorio SIEMPRE (limpio o no), y preserva el exit code original
# para que OnFailure= en aur-check.service siga disparando en warning/infeccion.

set -uo pipefail

SCRIPT_DIR="$(dirname "$0")"

"$SCRIPT_DIR/aur_check-v2.sh" --full
CHECK_EXIT=$?

"$SCRIPT_DIR/notify-desktop.sh" "$CHECK_EXIT"

exit "$CHECK_EXIT"
