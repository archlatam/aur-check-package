# AUR Malware Check — systemd timer + notificaciones

Sistema automatizado de chequeo diario contra la campaña de malware en AUR
(infostealer + eBPF rootkit vía paquetes npm/bun comprometidos, junio 2026),
con notificación push (ntfy) y popup de escritorio con sonido en Hyprland.

Host objetivo: Omarchy, PC de escritorio (Intel i3-2100).

## Archivos incluidos en este paquete

Este paquete trae 7 de los 9 archivos necesarios. **Faltan a propósito**
`package_list.txt` y `malicious_npm_packages.txt` porque son las listas de
paquetes comprometidos reales que ya tenías generadas/descargadas en tu
sistema — no se reconstruyen desde esta conversación para evitar que
queden desactualizadas o incompletas respecto a las que ya estás usando.
Si las necesitás de nuevo, copialas desde donde ya las tenías instaladas
(`/opt/aur-check/package_list.txt` y
`/opt/aur-check/malicious_npm_packages.txt`) o regenerá `package_list.txt`
con `./aur_check-v2.sh --refresh`.

## Qué hace cada pieza

| Archivo | Rol |
|---|---|
| `aur_check-v2.sh` | El chequeo en sí (ya lo tenías). 6 checks: paquetes instalados, logs históricos de pacman, servicios systemd sospechosos, rastros eBPF, cache npm, cache bun. |
| `package_list.txt` | Lista de paquetes AUR comprometidos conocidos (ya lo tenías). |
| `malicious_npm_packages.txt` | Lista de paquetes npm/bun maliciosos conocidos (ya lo tenías). |
| `run-and-notify.sh` | Wrapper: corre el chequeo, captura su exit code real, dispara el popup de escritorio, y preserva el exit code para que `OnFailure=` siga funcionando. |
| `notify-desktop.sh` | Popup en Hyprland (vía `notify-send`) + sonido (vía `paplay`) según resultado: limpio / warning / infectado / desconocido. Siempre se ejecuta, sin importar el resultado. |
| `notify.sh` | Notificación push a ntfy.sh. Solo corre cuando el servicio falla (exit ≠ 0). |
| `aur-check.service` | Unit de systemd que ejecuta `run-and-notify.sh` con sandboxing (`ProtectSystem=strict`, `PrivateTmp=true`, etc.) y dispara `OnFailure=` hacia la notificación de ntfy. |
| `aur-check.timer` | Dispara `aur-check.service` una vez por día, con jitter de hasta 30 min, persistente si la PC estaba apagada. |
| `notify-infection@.service` | Unit template que `OnFailure=` invoca; llama a `notify.sh` pasándole el nombre de la unidad que falló. |

## Flujo completo

```
aur-check.timer (diario, ~00:00–00:30)
        │
        ▼
aur-check.service ──ExecStart──> run-and-notify.sh
                                       │
                                       ├─> aur_check-v2.sh --full   (corre el chequeo real)
                                       │        captura $CHECK_EXIT (0/1/2)
                                       │
                                       ├─> notify-desktop.sh $CHECK_EXIT
                                       │        → popup notify-send (siempre)
                                       │        → sonido paplay (siempre, distinto por resultado)
                                       │
                                       └─> exit $CHECK_EXIT  (preserva el código real)
                                                │
                                    si CHECK_EXIT ≠ 0 (warning/infectado/error)
                                                │
                                                ▼
                              systemd dispara OnFailure=notify-infection@%N.service
                                                │
                                                ▼
                                  notify-infection@aur-check.service
                                                │
                                                ▼
                                          notify.sh aur-check.service
                                                │
                                                ├─> lee journalctl, extrae exit code + RESULT
                                                ├─> clasifica severidad (urgent/default/high)
                                                └─> POST a https://ntfy.sh/<tu-topic>
```

Notar que el popup (`notify-desktop.sh`) se dispara **siempre**, incluso en
resultado limpio — es la diferencia clave respecto a `notify.sh`, que solo
se dispara cuando el servicio falla (warning o infección).

## Sonidos usados (tema freedesktop, ya presentes en el sistema)

| Resultado | Exit code | Sonido |
|---|---|---|
| Limpio | 0 | `complete.oga` |
| Warning | 1 | `dialog-warning.oga` |
| Infectado | 2 | `alarm-clock-elapsed.oga` |
| Desconocido | otro | `dialog-warning.oga` |

Si alguno te resulta muy fuerte/largo, se puede cambiar editando la variable
`SOUND=` correspondiente dentro del `case` de `notify-desktop.sh`. Sonidos
disponibles en `/usr/share/sounds/freedesktop/stereo/`.

---

## Instalación paso a paso

### 0. Requisitos ya confirmados en este sistema

- `paplay`, `pw-play`, `canberra-gtk-play` instalados
- Server de audio activo en `/run/user/1000/pulse/native`
- Daemon de notificaciones de escritorio corriendo (confirmado con `notify-send` de prueba)
- Usuario gráfico: `m4teo` (UID 1000)

### 1. Crear el directorio de trabajo y copiar los archivos

Asumiendo que estos 8 archivos están en `~/Downloads/files/`:

```bash
sudo mkdir -p /opt/aur-check

sudo cp ~/Downloads/files/aur_check-v2.sh \
        ~/Downloads/files/package_list.txt \
        ~/Downloads/files/malicious_npm_packages.txt \
        ~/Downloads/files/notify.sh \
        ~/Downloads/files/notify-desktop.sh \
        ~/Downloads/files/run-and-notify.sh \
        /opt/aur-check/
```

### 2. Permisos

```bash
sudo chmod 755 /opt/aur-check/aur_check-v2.sh \
                /opt/aur-check/notify.sh \
                /opt/aur-check/notify-desktop.sh \
                /opt/aur-check/run-and-notify.sh

sudo chmod 644 /opt/aur-check/package_list.txt \
                /opt/aur-check/malicious_npm_packages.txt
```

### 3. Configurar el topic de ntfy (notificación push)

```bash
sudo nano /opt/aur-check/notify.sh
```

Confirmar/editar esta línea con un topic propio y no adivinable:

```bash
NTFY_URL="${NTFY_URL:-https://ntfy.sh/m4teo-omarchy-i3-aurcheck}"
```

Probar que el topic funciona:

```bash
curl -d "test" https://ntfy.sh/m4teo-omarchy-i3-aurcheck
```

Recomendado: instalar la app **ntfy** en el celular y suscribirse a ese mismo
topic para recibir push real, no solo poder consultarlo manualmente:

```bash
curl -s "https://ntfy.sh/m4teo-omarchy-i3-aurcheck/json?poll=1"
```

### 4. Confirmar el usuario objetivo en notify-desktop.sh

```bash
sudo nano /opt/aur-check/notify-desktop.sh
```

Verificar que `TARGET_USER="m4teo"` coincide con tu usuario real de sesión
gráfica. Si en el futuro cambia el usuario o el hostname, es la única línea
que hay que tocar.

### 5. Copiar las unit files a systemd

```bash
sudo cp ~/Downloads/files/aur-check.service /etc/systemd/system/
sudo cp ~/Downloads/files/aur-check.timer /etc/systemd/system/
sudo cp ~/Downloads/files/notify-infection@.service /etc/systemd/system/
```

### 6. Permisos de las unit files

```bash
sudo chmod 644 /etc/systemd/system/aur-check.service
sudo chmod 644 /etc/systemd/system/aur-check.timer
sudo chmod 644 /etc/systemd/system/notify-infection@.service
```

### 7. Recargar systemd y verificar sintaxis

```bash
sudo systemctl daemon-reload
sudo systemd-analyze verify aur-check.service aur-check.timer notify-infection@.service
```

Sin output = todo bien formado.

### 8. Habilitar el timer

```bash
sudo systemctl enable --now aur-check.timer
systemctl list-timers aur-check.timer
```

### 9. Probar una corrida manual completa

```bash
sudo systemctl start aur-check.service
journalctl -u aur-check.service -n 70 --no-pager
```

Deberías ver:
- Los 6 checks corriendo
- Línea `RESULT: CLEAN/WARNINGS/INFECTED`
- Líneas `notify-desktop: popup enviado a m4teo (exit=N)`
- El popup apareciendo en pantalla con sonido

### 10. Probar la notificación de ntfy (solo se dispara en fallo)

Como un chequeo limpio no dispara `OnFailure=`, para probar la cadena de
notificación push sin esperar una infección real:

```bash
sudo systemctl start notify-infection@aur-check.service
journalctl -u "notify-infection@aur-check.service" -n 20 --no-pager
curl -s "https://ntfy.sh/m4teo-omarchy-i3-aurcheck/json?poll=1" | tail -3
```

### 11. Probar los tres sonidos/popups manualmente (opcional)

```bash
sudo /opt/aur-check/notify-desktop.sh 0   # limpio
sudo /opt/aur-check/notify-desktop.sh 1   # warning
sudo /opt/aur-check/notify-desktop.sh 2   # infectado
```

### 12. Limpieza

```bash
rm -rf ~/Downloads/files
```

---

## Verificación rápida post-instalación

```bash
# Timer activo y próxima corrida
systemctl list-timers aur-check.timer

# Última corrida del chequeo
journalctl -u aur-check.service -n 30 --no-pager

# Logs propios del script (uno por corrida)
ls -la /opt/aur-check/aur-check-*.log

# Estado de las unidades
systemctl status aur-check.timer aur-check.service
```

---

## Mantenimiento (no se actualiza solo)

### Listas de paquetes desactualizadas

`package_list.txt` y `malicious_npm_packages.txt` quedan congelados en el
estado en que se copiaron. El script soporta `--refresh` para actualizar
`package_list.txt` desde el HedgeDoc oficial de Arch, pero no está activado
por defecto. Para refrescar manualmente:

```bash
cd /opt/aur-check
sudo ./aur_check-v2.sh --refresh --full
```

### Ventana de fechas hardcodeada

`START_DATE=2026-06-09` / `END_DATE=2026-06-12` es específica de esta
campaña. Pasado un tiempo, si la campaña ya no es relevante o aparece una
nueva, hay que decidir entre actualizar las fechas o correr con
`--all-time` para ignorar la ventana de recencia.

### Logs sin rotar

Cada corrida deja un archivo `aur-check-<fecha>.log` en `/opt/aur-check/`.
No rotan solos. Limpieza manual ocasional:

```bash
# Borrar logs de mas de 30 dias
find /opt/aur-check -name "aur-check-*.log" -mtime +30 -delete
```

O agregar una entrada de `logrotate` si se prefiere automatizar esto también.

### Dependencia de sesión gráfica para el popup

El popup y el sonido solo aparecen si la sesión de Hyprland del usuario
`m4teo` está activa en el momento en que corre el timer (~00:00–00:30). Si
la PC está suspendida o sin sesión iniciada en ese momento, el popup
simplemente no se muestra (no rompe nada), pero la notificación push de
ntfy sigue funcionando igual porque no depende de sesión gráfica — es el
canal de respaldo para cuando no estás frente a la pantalla.

---

## Troubleshooting de esta instalación (problemas ya resueltos)

Estos dos bugs aparecieron durante la instalación original y ya están
corregidos en los archivos de este paquete — se documentan por si se
vuelve a tocar la configuración a mano:

1. **`mktemp: Read-only file system`** — con `ProtectSystem=strict` sin
   `PrivateTmp=true`, el check de logs históricos no podía crear su
   archivo temporal en `/tmp`. Solución: agregar `PrivateTmp=true` al
   `[Service]` de `aur-check.service`.

2. **`notify-infection@aur-check.service.service`** (sufijo duplicado) —
   `OnFailure=notify-infection@%n.service` usaba `%n`, que ya incluye el
   `.service`. Solución: usar `%N` en su lugar, que se expande sin el
   sufijo de tipo.
