# Guía de usuario de Winvela

[Todos los idiomas](../../README.md#user-guides)

## Conectarte a un PC

1. Pulsa **⌘N**. Escribe el nombre o la dirección IP del equipo, el puerto (normalmente 3389) y el usuario de Windows. Si hace falta, usa `DOMAIN\user`.
2. Introduce la contraseña de Windows. Activa **Guardar credenciales en el llavero** para que Winvela la recuerde en este Mac. Guarda el perfil con **⌘S**.
3. Pulsa **Conectar**. Es posible que macOS solicite acceso a la red local. Si aparece «**Verifica el certificado**», confirma la huella SHA-256 con el propietario o el administrador del PC por un canal de confianza. Cancela la conexión si no puedes verificarla.
4. **Conectar una vez** conserva la huella guardada sin cambios. **Recordar y conectar** guarda la huella verificada para todos los perfiles con el mismo servidor y puerto. Si cambia, comprueba la nueva antes de aceptarla. Para eliminarla, haz clic con el botón derecho en el PC y elige **Olvidar certificado**.

Con **Importar** puedes seleccionar conexiones de Windows App o archivos `.rdp`. También puedes arrastrar los archivos al formulario. Revisa las direcciones y cuentas antes de guardar. Winvela descarta las contraseñas y omite los perfiles de RemoteApp y RD Gateway. Si no puedes exportar desde Windows App, usa archivos `.rdp`.

## Asistencia remota

**Archivo → Verificar invitación de Windows…**

`.msrcIncident` (v2) — Introduce la contraseña de la invitación. Winvela comprueba el archivo en este Mac sin conectarse al PC ni guardar la contraseña.

**Solicitar acceso visual** (SHA-2) — Función experimental. Selecciona una dirección en una red de confianza o una VPN. La pantalla aparecerá cuando el usuario de Windows lo permita. Haz clic en **Solicitar control** y espera a que el usuario de Windows autorice el control por separado. Pulsa **Esc** para volver al modo de solo visualización.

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

## Winvela MCP

**⌘,** → **Agentes de IA** → **MCP…**

Elige qué conexiones ven los agentes locales. Confirma por separado el acceso a la lista, cada conexión y el control. Mantén Winvela abierta.

Activa MCP y copia la configuración en tu cliente. El agente puede ejecutar comandos y enviar el contenido de la pantalla a su proveedor. Pulsa **Detener** para retirar el control sin desconectarte. El permiso caduca tras 5 minutos de inactividad o 15 minutos en total.

[Winvela MCP (EN)](../mcp.md)

## Trabajar con varios escritorios

Pulsa el botón flotante para mostrar la barra de herramientas. Arrástralo para moverlo. El icono de la barra lateral muestra las sesiones y conexiones. Pulsa **Ocultar** para ocultar la barra o fíjala para reservar espacio encima del escritorio.

Activa **Abrir en una ventana independiente** para recuperar el tamaño y la posición de la ventana de ese PC al volver a conectarte. Puedes mover una sesión entre ventanas sin volver a conectarte. Si cierras una ventana independiente, la conexión sigue en la lista de sesiones. Pulsa **Desconectar** para terminarla. Al salir de Winvela se cierran todas las conexiones.

| Atajo | Acción |
| --- | --- |
| ⌘1 | Volver a **Conexiones** |
| ⌘F | Enviar Ctrl+F a la sesión activa de Windows o buscar un PC guardado en **Conexiones** |
| ⌘, | Cambiar el idioma o el portapapeles compartido para todas las ventanas |
| ⌘⇧B | Fijar o soltar la barra de la sesión |
| ⌃⌘F | Entrar o salir de la pantalla completa |

Usa **Win** o **Ctrl Alt Del** en la barra para enviar esos atajos a Windows. **Texto** envía caracteres con la distribución de teclado del Mac. Elige **Teclas** si una aplicación necesita las pulsaciones físicas y la distribución de Windows.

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

## Actualizar Winvela

Mientras está abierta, Winvela busca versiones estables en GitHub una vez al día. Para detener la búsqueda en segundo plano, desactiva **Buscar actualizaciones** en **Ajustes** (⌘,). En cualquier momento puedes elegir **Winvela** → **Buscar actualizaciones…**

El aviso automático aparece al volver a **Conexiones** sin sesiones abiertas ni cambios de perfil pendientes de guardar. Si la versión incluye notas, puedes desplazarte por ellas en la ventana de actualización y leerlas en el idioma original.

Elige **Más tarde** para posponer la actualización o **Instalar al salir** para descargar y verificar la nueva versión. Espera el aviso de que está lista. Para cancelarla, abre la opción de actualización del menú Winvela y elige **Cancelar actualización**.

Termina las sesiones y sal de Winvela de la forma habitual. La próxima vez se abrirá la nueva versión. Si falla la actualización, comprueba que Winvela esté en Aplicaciones y que tengas permiso de escritura. Las compilaciones propias requieren actualizaciones firmadas con la misma identidad.

## Datos locales

Los perfiles, nombres de cuenta, ajustes y huellas de certificados RDP y de claves de servidor SSH se guardan en `~/Library/Application Support/Winvela/`. Las posiciones de las ventanas usan el dominio de preferencias `local.winvela.rdp`. El servicio integrado Winvela Access guarda las contraseñas en el llavero de macOS. Un aviso del llavero se refiere a credenciales locales. La verificación de un certificado confirma la identidad del PC remoto.
