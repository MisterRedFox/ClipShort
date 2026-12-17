# ClipShort - Gestor de portapapeles y shortcuts (RAD Studio 12, Windows + Android)

## Archivos

| Archivo | Contenido |
|---|---|
| `ClipShort.dpr` | Programa principal (una sola instancia en Windows) |
| `uMain.pas` / `uMain.fmx` | Ventana principal. Toda la interfaz se crea en código |
| `uDatabase.pas` | SQLite con FireDAC: shortcuts, historial y ajustes, más exportar e importar JSON |
| `uSync.pas` | Sincronización Windows y Android por HTTP local (Indy, puerto 8765) |
| `uPlatform.pas` | Código propio de Windows (hook de teclado, bandeja, portapapeles) y de Android (compartir) |
| `uTheme.pas` | Colores del modo claro y oscuro |
| `android/clipshort-expander.jar` | Servicio de accesibilidad ya compilado (autocompletado en otras apps de Android) |
| `android/java/.../ClipShortExpander.java` | Código fuente del servicio |
| `android/res/xml/clipshort_accessibility.xml` | Configuración del servicio |
| `android/res/values/clipshort_strings.xml` | Descripción que muestra Android en Accesibilidad |
| `android/manifest_bloque.xml` | Bloque para pegar en `AndroidManifest.template.xml` |
| `android/compilar_jar.bat` | Recompila el `.jar` si modificas el `.java` |

## Abrir y compilar

1. Descomprime el ZIP en una carpeta **nueva y vacía**.
2. En RAD Studio 12: **File > Open Project** y elige `ClipShort.dpr`. El IDE crea `ClipShort.dproj` y `ClipShort.res`.
3. En **Projects**, clic derecho en *Target Platforms > Add Platform* y agrega **Windows 64-bit** y **Android 64-bit**.
   - Si no aparece Android, el IDE tomó el proyecto como VCL. En ese caso:
     1. Crea **File > New > Multi-Device Application - Delphi > Blank Application** en otra carpeta.
     2. Quita `Unit1` del proyecto.
     3. Agrega los 5 `.pas` con **Project > Add to Project**.
     4. Reemplaza el contenido de **Project > View Source** con el de `ClipShort.dpr`.
     5. Guarda solo el proyecto, no uses *Save All* sobre archivos que ya existen.
4. Compila primero en **Windows 32 o 64** y después en **Android 64**.

> El código no se ha compilado todavía. Si el compilador marca algún error, pásame el mensaje exacto con la línea y lo corrijo.

### Permisos de Android

En **Project > Options > Application > Uses Permissions** (configuración Android 64), activa:

- Internet
- Access network state

Sin el permiso de Internet la sincronización no funciona. Los permisos de Wi-Fi y multicast que se usaban con App Tethering ya no son necesarios.

### Firewall de Windows

La primera vez que abras ClipShort, Windows preguntará si puede usar la red. Acepta en **redes privadas y públicas**. ClipShort recibe la sincronización en el puerto TCP **8765**.

### Autocompletado en otras apps de Android (una sola vez)

1. Copia la carpeta `android` del ZIP dentro de la carpeta del proyecto.
2. **Librería:** en *Projects* > *Target Platforms* > *Android 64-bit* > *Libraries*, clic derecho > **Add…** y elige `android\clipshort-expander.jar`.
3. **Recursos:** en **Project > Deployment**, con la configuración *All configurations - Android 64-bit platform*, usa **Add Files** y agrega:
   - `android\res\xml\clipshort_accessibility.xml` con *Remote Path* `res\xml\`
   - `android\res\values\clipshort_strings.xml` con *Remote Path* `res\values\`
4. **Manifiesto:** abre `AndroidManifest.template.xml` (en la carpeta del proyecto) y pega el contenido de `android\manifest_bloque.xml` justo antes de `</application>`.
5. Compila e instala en el teléfono. En ClipShort ve a **Ajustes > Abrir ajustes de accesibilidad**, entra a **ClipShort - autocompletado** y actívalo.
   - Si el interruptor aparece en gris: Ajustes de Android > Apps > ClipShort > menú ⋮ > **Permitir ajustes restringidos**, y vuelve a intentarlo.

## Cómo funciona

### Portapapeles
- **Windows:** cada vez que copias algo en cualquier programa se guarda en el historial (`AddClipboardFormatListener`).
- **Android:** desde Android 10 el sistema solo deja leer el portapapeles a la app que está en primer plano. ClipShort guarda lo copiado al abrirse y mientras está abierta (revisa cada 1.5 s).
- Puedes buscar, copiar de nuevo, fijar (los fijados no se borran), borrar, o convertir un elemento en shortcut.

### Shortcuts (autocompletado)
- **Windows:** escribe la abreviatura en cualquier programa y pulsa **Espacio** (o Tab, según Ajustes). ClipShort borra la abreviatura y escribe el texto completo. Respeta los saltos de línea.
- **Android:** con el servicio de accesibilidad activado, escribe la abreviatura y un **espacio** en cualquier app y se reemplaza por el texto. En campos normales (WhatsApp, Mensajes, Telegram) cambia el texto directamente. En editores de notas y buscadores, si eso no funciona, usa un plan B: selecciona la abreviatura, pone el texto en el portapapeles y pega (después intenta devolver lo que tenías copiado). No funciona en campos de contraseña (a propósito) ni en apps que no permiten pegar desde accesibilidad (Google Docs, algunos juegos, terminales). También puedes buscar el shortcut dentro de ClipShort y tocarlo para copiarlo.
- Recomendación: usa un prefijo (`;dir`, `/firma`) para que no se active con palabras normales. Evita acentos en las abreviaturas.
- En el icono de la bandeja (clic derecho) puedes **pausar** el autocompletado o salir. Cerrar la ventana la manda a la bandeja; se puede cambiar en Ajustes.

### Sincronización
1. Abre ClipShort en la PC y en el teléfono, conectados a la misma red (Wi-Fi o el hotspot del teléfono).
2. Escribe el **mismo código** (mínimo 4 caracteres) en la pestaña Sincronizar de ambos.
3. En uno de los dos, escribe la **IP del otro** (aparece en la pestaña Sincronizar del otro) y pulsa **Sincronizar ahora**.

Para probar la conexión, abre `http://IP-del-otro:8765/ping` en un navegador; debe mostrar "ClipShort" y el nombre del dispositivo.

Lo más fácil es sincronizar **desde la PC hacia el teléfono**: así la PC solo hace una conexión de salida y su firewall no estorba. Para sincronizar desde el teléfono hacia la PC, Windows debe permitir a ClipShort recibir conexiones (ver Firewall).

Si un shortcut se editó en los dos dispositivos, gana la edición más reciente. Los borrados también se sincronizan. Se sincronizan los **shortcuts**, no el historial del portapapeles. Las redes que aíslan a los clientes (muchas de escuelas u oficinas) no permiten sincronizar.

### Modo claro y oscuro
Se cambia con el botón ◐ de la barra superior o en Ajustes (Claro, Oscuro o Sistema). En Windows también se oscurece la barra de título.

## Dónde se guardan los datos
- Windows: `%APPDATA%\ClipShort\clipshort.db`
- Android: carpeta privada de la app (se borra al desinstalarla)

## Notas
- Algunos antivirus pueden avisar por el hook de teclado (`WH_KEYBOARD_LL`). Es la misma técnica que usan AutoHotkey y otros expansores de texto. ClipShort solo guarda en memoria las últimas teclas para compararlas con tus abreviaturas y no las guarda en disco.
- Si `FireDAC.Phys.SQLiteWrapper.Stat` diera error al compilar para Android, quítalo del `uses` de `uDatabase.pas`. FireDAC usará el SQLite del sistema.
