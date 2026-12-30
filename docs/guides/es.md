# Guía de usuario de Winvela

**Winvela 0.28.4** | macOS 14+ | Apple silicon

[Todos los idiomas](../../README.md#user-guides) | [RDP](#conectarte-a-un-pc) | [VPN](#vpn) | [VNC](#vnc) | [SSH / SFTP](#ssh-y-sftp) | [Asistencia remota](#asistencia-remota) | [MCP + Codex](#winvela-mcp)

## Conectarte a un PC

1. Pulsa **⌘N**. Escribe el nombre o la dirección IP del equipo, el puerto (normalmente 3389) y el usuario de Windows. Si hace falta, usa `DOMAIN\user`.
2. Introduce la contraseña de Windows. Activa **Guardar credenciales en el llavero** para que Winvela la recuerde en este Mac. Guarda el perfil con **⌘S**.
3. Pulsa **Conectar**. Es posible que macOS solicite acceso a la red local. Si aparece «**Verifica el certificado**», confirma la huella SHA-256 con el propietario o el administrador del PC por un canal de confianza. Cancela la conexión si no puedes verificarla.
4. **Conectar una vez** conserva la huella guardada sin cambios. **Recordar y conectar** guarda la huella verificada para todos los perfiles con el mismo servidor y puerto. Si cambia, comprueba la nueva antes de aceptarla. Para eliminarla, haz clic con el botón derecho en el PC y elige **Olvidar certificado**.

Con **Importar** puedes seleccionar conexiones de Windows App o archivos `.rdp`. También puedes arrastrar los archivos al formulario. Revisa las direcciones y cuentas antes de guardar. Winvela descarta las contraseñas y omite los perfiles de RemoteApp y RD Gateway. Si no puedes exportar desde Windows App, usa archivos `.rdp`.

## VPN

**Ajustes** (⌘,) → **Perfiles VPN** → **VPN…** → **Importar…**

Importa un archivo `.conf` de confianza para WireGuard o AmneziaWG, o `.ovpn` para OpenVPN. Winvela lo guarda en el llavero y solo lo usa en las conexiones que elijas.

Para OpenVPN usa un perfil con certificados y claves integrados. Si contiene `auth-user-pass`, introduce tus credenciales de VPN durante la importación.

Asigna un nombre al perfil, guárdalo y prueba la conexión. En la ficha del PC, elige la VPN y pulsa **⌘S**. El túnel se cierra con la última sesión.

Usa la IP interna del PC o un nombre que pueda resolver el DNS de la VPN. `AllowedIPs` solo se aplica a WireGuard y AmneziaWG. Si la VPN falla, Winvela no se conectará directamente.

## Asistencia remota

**Archivo → Verificar invitación de Windows…**

`.msrcIncident` (v2) — Introduce la contraseña de la invitación. Winvela comprueba el archivo en este Mac sin conectarse al PC ni guardar la contraseña.

**Solicitar acceso visual** (SHA-2) — Función experimental. Selecciona una dirección en una red de confianza o una VPN. La pantalla aparecerá cuando el usuario de Windows lo permita. Haz clic en **Solicitar control** y espera a que el usuario de Windows autorice el control por separado. Pulsa **Esc** para volver al modo de solo visualización.

Si el usuario de Windows rechaza o retira el control, puedes seguir viendo la pantalla. Si no responde en 60 segundos, vuelve a conectarte para repetir la solicitud. Cierra la ventana para terminar. La asistencia remota no comparte portapapeles, archivos, audio ni micrófono.

## VNC

**⌘N** → **Protocolo** → **VNC**

Elige **VNC** e introduce la dirección del servidor, el puerto (normalmente 5900) y la contraseña VNC. Introduce de 1 a 8 caracteres ASCII imprimibles.

El servidor determina la resolución. El audio, el portapapeles compartido y los ajustes de pantalla de Windows solo están disponibles con RDP.

Una conexión VNC directa no cifra la sesión. Usa una red de confianza o una VPN y una contraseña exclusiva para VNC.

Conéctate primero por SSH al mismo equipo. Verifica y guarda la clave del servidor. En **Túnel SSH**, elige un perfil SSH con una contraseña guardada o una clave privada sin frase de contraseña. Configura el servidor VNC para aceptar solo conexiones locales. Winvela accede al puerto VNC de `127.0.0.1` a través de SSH. Si falla el túnel, no intenta una conexión directa.

## SSH y SFTP

Pulsa **⌘N** y elige **SSH** para usar el terminal integrado o **SFTP** para explorar archivos. Crea un perfil para cada protocolo. Introduce la dirección del servidor, el puerto (normalmente 22) y el nombre de usuario. Elige el método en **Autenticación**.

- **Contraseña** es la opción predeterminada. Introduce la contraseña del servidor. Si activas **Guardar credenciales en el llavero**, Winvela guardará las contraseñas de SSH y SFTP por separado.
- Para usar una clave, selecciona **Clave privada** y pulsa **Elegir clave…**. Abre el archivo de clave privada, que suele estar en la carpeta oculta `~/.ssh`. El archivo `.pub` contiene la clave pública. Si la clave privada está cifrada, introduce su frase de contraseña en cada conexión. El perfil solo guarda la ruta de la clave. Winvela no guarda la frase de contraseña.

Pulsa **Conectar**. Verifica la huella SHA-256 de la clave del servidor con el administrador por un canal de confianza. Elige **Recordar y conectar** para confiar en la clave tanto en SSH como en SFTP si coinciden la dirección y el puerto. Si la clave cambia, verifica la nueva huella antes de aceptarla. En caso de duda, cancela la conexión.

En el terminal **SSH**, Winvela espera a que el servidor muestre el primer carácter de cada línea y luego muestra los siguientes al instante. Los programas remotos pueden ocultar la entrada sin avisar. Antes de escribir datos confidenciales, desactiva la vista previa con el botón del teclado de la barra de herramientas. El ajuste se aplica a la sesión actual.

En **SFTP**, haz doble clic en una carpeta para abrirla o pulsa **⌘↑** para subir un nivel. Pulsa **Subir** para seleccionar archivos y carpetas del Mac y enviarlos a la carpeta abierta en el servidor. Para descargarlos, selecciona los elementos en el servidor, pulsa **Descargar** y elige una carpeta en el Mac. Mantén pulsada **⌘** para seleccionar elementos sueltos o **Mayús** (**Shift**) para un intervalo.

En ambas direcciones se transfieren todas las subcarpetas, incluso las vacías. Excluye los enlaces simbólicos y los archivos especiales. Elige un destino sin elementos con los mismos nombres. Winvela no sobrescribe los datos existentes. Puedes consultar la velocidad y el tiempo restante o cancelar la transferencia.

## Trabajar con varios escritorios

Pulsa el botón flotante para mostrar la barra de herramientas. Arrástralo para moverlo. El icono de la barra lateral muestra las sesiones y conexiones. Pulsa **Ocultar** para ocultar la barra o fíjala para reservar espacio encima del escritorio.

Activa **Abrir en una ventana independiente** para recuperar el tamaño y la posición de la ventana de ese PC al volver a conectarte. Puedes mover una sesión entre ventanas sin volver a conectarte. Si cierras una ventana independiente, la conexión sigue en la lista de sesiones. Pulsa **Desconectar** para terminarla. Al salir de Winvela se cierran todas las conexiones.

| Atajo | Acción |
| --- | --- |
| ⌘N | Nuevo ordenador |
| ⌘⇧N | Nueva carpeta |
| ⌘O | Importar archivos .rdp |
| ⌘S | Guardar |
| ⌘1 | Volver a **Conexiones** |
| ⌘F | Buscar en el terminal SSH o entre los equipos guardados. En RDP y VNC, enviar Ctrl+F |
| ⌘, | Abrir los ajustes de idioma, portapapeles, actualizaciones y MCP |
| ⌘⇧B | Fijar u ocultar la barra en RDP y VNC. Mostrarla u ocultarla en SSH y SFTP |
| ⌘↑ | SFTP — Carpeta superior |
| ⌘↓ / ↩ | Abrir la carpeta seleccionada en la lista SFTP o iniciar la descarga |
| ⌘R | Actualizar la lista SFTP |
| ⌃⌘F | Entrar o salir de la pantalla completa |

Usa **Win** o **Ctrl Alt Del** en la barra para enviar esos atajos a Windows. Haz clic en el icono del teclado de la barra. Elige **Teclado del Mac** para escribir como en el Mac o **Teclado del PC** para que Windows interprete las pulsaciones con su propia distribución. Una marca indica el modo activo.

## Ajustar la pantalla y la conexión

**Ajustar a la ventana** solicita las dimensiones disponibles en píxeles, incluida la escala Retina. Mientras cambias el tamaño de la ventana, Winvela ajusta la imagen. Después pide la nueva resolución si el servidor admite Display Control. Con resolución fija o sin esta función, la imagen conserva sus proporciones y puede mostrar márgenes.

**Escala de Windows** ajusta por separado el tamaño del texto y los controles. Por ejemplo, un 150 % equivale a 144 DPI. Guarda el perfil y vuelve a conectarte.

**Automático (TCP + UDP)** solicita UDP además de TCP. La barra muestra los protocolos acordados. Es posible que la red o las directivas del servidor solo permitan TCP. Para comparar, selecciona **Solo TCP**, vuelve a conectarte y repite la tarea con la misma resolución. RTT mide el tiempo de ida y vuelta por la red. La demora total entre una pulsación y la imagen en pantalla incluye otros factores.

## Copiar texto, imágenes y archivos

**Portapapeles compartido** está activado de forma predeterminada. Pulsa **⌘,** para desactivarlo o consultar el estado del canal de la sesión activa. El equipo remoto puede permitir el texto y bloquear los archivos.

- **Del Mac a Windows** — Copia en el Mac, selecciona el destino remoto y pulsa **⌘V** o **Ctrl+V**. Copia los archivos en el Finder y pégalos en una carpeta del Explorador de archivos.
- **De Windows al Mac** — Copia en la sesión activa y pega en el Mac con **⌘V**. Para archivos y carpetas, elige **Copiar** en el Explorador o pulsa **Ctrl+C**. Espera a ver «**Archivos listos**» antes de pegar en el Finder. Hasta entonces, el portapapeles puede conservar el elemento anterior. Si el menú contextual no inicia la transferencia, prueba con **Ctrl+C**.

El indicador muestra la velocidad y el tiempo restante estimado. Cambiar de sesión, abrir los ajustes, desactivar el portapapeles compartido o copiar otro elemento puede cancelar la descarga. Deja espacio para los archivos temporales y la copia de destino. El servidor debe admitir archivos de 4 GiB o más para transferirlos. Las rutas relativas admiten hasta 259 unidades de código UTF-16. No se admiten enlaces simbólicos, archivos especiales ni rutas duplicadas.

## Activar el sonido o el micrófono

Los tres controles de audio están desactivados al principio. Activa la reproducción o el micrófono en el perfil del PC y vuelve a conectarte. El micrófono también requiere permiso de macOS.

Si quieres cambiar ambos ajustes sin reconectar, activa **Controlar el sonido y el micrófono en la sesión** antes de conectarte. Así se negocian ambos canales al iniciar sesión. Windows puede seguir enviando audio aunque lo silencies. Para evitar ese tráfico, deja desactivados el control durante la sesión y la reproducción.

## Winvela MCP

Winvela incluye un servidor MCP local desactivado de forma predeterminada. No hace falta instalar nada en el PC remoto. Mantén Winvela abierta en el mismo Mac que Codex.

**Ajustes** (⌘,) → **Agentes de IA** → **MCP…**

Primero activa MCP. Después marca solo los perfiles guardados que quieras compartir. Empieza con un equipo de prueba.

> El agente puede ejecutar comandos con los permisos del usuario remoto. El proveedor de IA podría recibir capturas, texto del terminal y nombres de archivos. Cierra los documentos confidenciales. Introduce las contraseñas solo en Winvela.

### Configurar Codex

Usa las herramientas de `winvela` en Codex y deja que Codex inicie Winvela directamente con `--mcp`. Si usas un script de Python o de shell, es posible que Winvela no pueda verificar la identidad de Codex y desactive **Permitir siempre**.

Elige un método. En Winvela, pulsa **Codex** → **Copiar**. Añade el bloque a `~/.codex/config.toml` o actualiza la sección existente sin duplicarla. El ejemplo supone que Winvela está en Aplicaciones.

```toml
[mcp_servers.winvela]
command = "/Applications/Winvela.app/Contents/MacOS/Winvela"
args = ["--mcp"]
```

Si tienes la CLI de Codex, puedes ejecutar el primer comando en Terminal en vez de editar el archivo. El segundo comprueba ambos métodos. Ajusta la ruta si moviste la app.

```sh
codex mcp add winvela -- /Applications/Winvela.app/Contents/MacOS/Winvela --mcp
codex mcp get winvela
```

**Después de la configuración y de cada actualización de Winvela**, abre Winvela, sal por completo de la app donde usas Codex (⌘Q) y vuelve a abrirla. Si usas Codex CLI, sal del programa y vuelve a iniciarlo en Terminal. Comprueba que `winvela` aparezca en `/mcp`.

Para otros clientes MCP, copia la configuración **JSON** de Winvela. [Codex MCP ↗](https://developers.openai.com/codex/mcp/)

### Primera prueba y permisos

> Muéstrame los perfiles compartidos y las sesiones activas de Winvela. No te conectes ni solicites el control.

Confirma solo las solicitudes que hayas iniciado. Pulsa **Permitir** en Winvela en un plazo de 55 segundos. El nombre del cliente no se verifica. Varios chats pueden compartir un proceso y el acceso a la lista.

Conectarte puede interrumpir a quien esté usando el PC. Verifica la identidad del servidor en Winvela. El control se concede por separado para una sola sesión visible. Winvela deja de pedir confirmación para cada acción durante ese permiso.

**Permitir siempre** guarda la decisión para el cliente verificado incluso después de reiniciar. La lista se limita a la selección actual. Conexión y control se guardan por separado para cada perfil. El permiso cubre todos los chats del cliente. Detener el control manualmente borra el permiso de control correspondiente. Usa **Restablecer permisos** en los ajustes de MCP para borrar todas las decisiones.

Para la siguiente prueba, abre un documento en blanco en una sesión RDP de prueba y deja la ventana visible. Si hay varias sesiones, indica el nombre de la que quieres usar.

> Solicita el control de mi sesión RDP de prueba. Describe la ventana activa y devuelve el control inmediatamente sin escribir ni hacer clic.

Espera a que terminen las transferencias por el portapapeles RDP. La sincronización se pausa durante el control. Para la asistencia remota, selecciona la sesión abierta y solicita también permiso de control al usuario de Windows.

Haz clic en **MCP** en la barra de menús de macOS o elige **Winvela → Detener el control por MCP**. La sesión seguirá abierta. No deshace los comandos enviados. El permiso caduca tras 5 minutos de inactividad o 15 minutos en total. Para revocar también el acceso a la lista, desactiva MCP.

### 14 herramientas MCP

Usa primero una de las dos herramientas de listado. Para conectarte utiliza `profileId` y para actuar en una sesión, `sessionId`. Las últimas ocho herramientas requieren control.

| Herramienta | Protocolo | Función |
| --- | --- | --- |
| `winvela_list_connections` | RDP, VNC, SSH, SFTP | Mostrar los perfiles compartidos y los protocolos |
| `winvela_list_sessions` | Todos | Enumerar las sesiones y su estado |
| `winvela_session_stats` | Todos | Consultar transporte, latencia y dimensiones disponibles |
| `winvela_request_connection` | RDP, VNC, SSH, SFTP | Solicitar una conexión con un perfil guardado |
| `winvela_request_control` | Todos | Solicitar control temporal |
| `winvela_release_control` | Todos | Devolver el control sin desconectar |
| `winvela_screenshot` | RDP, VNC, Asistencia remota | Capturar solo el escritorio remoto, hasta 1600 píxeles en el lado mayor |
| `winvela_mouse` | RDP, VNC, Asistencia remota | Mover el puntero, hacer clic, arrastrar o desplazar con `frameId` y las coordenadas de la última captura |
| `winvela_type_text` | RDP, VNC, Asistencia remota, SSH | Escribir texto en el escritorio o en SSH |
| `winvela_key` | RDP, VNC, Asistencia remota, SSH | Enviar una tecla o un atajo, incluido Intro |
| `winvela_terminal` | SSH | Leer las líneas visibles de SSH |
| `winvela_sftp_list` | SFTP | Mostrar hasta 100 elementos remotos por página |
| `winvela_sftp_open` | SFTP | Abrir una carpeta remota |
| `winvela_sftp_transfer` | SFTP | Solicitar una carga o descarga. Tú eliges los archivos locales o el destino en el Mac |

### Solución de problemas

Si faltan herramientas o aparece `Transport closed`, comprueba la ruta de Winvela con `codex mcp get winvela` y reinicia Codex. Si falta un PC, comprueba su perfil y selección. Para enviar entradas, restaura la ventana y cierra los diálogos locales. Repite las solicitudes caducadas.

Para eliminar la entrada de Codex, ejecuta `codex mcp remove winvela`.

[Referencia técnica (EN)](../mcp.md)

## Actualizar Winvela

Mientras está abierta, Winvela busca versiones estables en GitHub una vez al día. Para detener la búsqueda en segundo plano, desactiva **Buscar actualizaciones** en **Ajustes** (⌘,). En cualquier momento puedes elegir **Winvela** → **Buscar actualizaciones…**

El aviso automático aparece al volver a **Conexiones** sin sesiones abiertas ni cambios de perfil pendientes de guardar. Si la versión incluye notas, puedes desplazarte por ellas en la ventana de actualización y leerlas en el idioma original.

Elige **Más tarde** para posponer la actualización o **Instalar al salir** para descargar y verificar la nueva versión. Espera el aviso de que está lista. Para cancelarla, abre la opción de actualización del menú Winvela y elige **Cancelar actualización**.

Termina las sesiones y sal de Winvela de la forma habitual. La próxima vez se abrirá la nueva versión. Si falla la actualización, comprueba que Winvela esté en Aplicaciones y que tengas permiso de escritura. Las compilaciones propias requieren actualizaciones firmadas con la misma identidad.

## Datos locales

Los perfiles, nombres de cuenta, ajustes y huellas de certificados RDP y de claves de servidor SSH se guardan en `~/Library/Application Support/Winvela/`. Las posiciones de las ventanas usan el dominio de preferencias `local.winvela.rdp`. El servicio integrado Winvela Access guarda las contraseñas en el llavero de macOS. Un aviso del llavero se refiere a credenciales locales. La verificación de un certificado confirma la identidad del PC remoto.
