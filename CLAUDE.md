# Heyday — contexto para Claude

Plugin de la barra de Omarchy para HEY Calendar: la próxima reunión en la
barra, una agenda de hoy y mañana, y una semana donde se eligen horarios para
**proponer** (quedan apartados en el calendario Maybe hasta confirmar uno),
**agendar** o **bloquear**. Público en https://github.com/lordyoyi/heyday (MIT).

Leer primero: `README.md` (qué hace, para quién, qué comandos corre) y
`CHANGELOG.md` (cómo llegó hasta aquí). Este archivo es lo que **no** se deduce
del código: las reglas, las decisiones con su porqué, las trampas que ya
costaron tiempo y el estado. **Al cerrar una sesión con algo nuevo, actualiza
"Estado" abajo y haz commit.**

## Dónde vive y cómo se trabaja

- **La carpeta es el repo.** El plugin corre desde
  `~/.config/omarchy/plugins/io.github.lordyoyi.heyday`, que es un clon de
  GitHub. Se edita ahí, se prueba ahí y se sube con commit + push (Claude lo
  hace sin que se lo pidan). No hay otra copia en `~/Work`.
- Instalado en el **Zenbook** (uso diario, checkout de trabajo) y en **notro**
  (desde 2026-12-06, instalado por SSH desde `main`). En otra máquina:
  `omarchy plugin add https://github.com/lordyoyi/heyday.git --enable`; se
  actualiza con `omarchy plugin update io.github.lordyoyi.heyday`.
- **Por SSH** el shell no tiene `OMARCHY_PATH`: `plugin add --enable --yes`
  clona pero no activa. Activar con
  `bash -lc "omarchy plugin enable io.github.lordyoyi.heyday"` (queda en el
  centro de la barra, después del clima).
- **Un cambio en QML necesita `omarchy restart shell`.** Desactivar y activar
  el plugin vuelve a correr el código viejo compilado.
- Cada push con cambios visibles: subir `version` en `manifest.json` y anotar
  en `CHANGELOG.md`. Desde que está en el marketplace, cada push le llega a
  quien actualice.
- Tests: `TZ=America/Santiago node --test tests/*.test.js` (con el glob: Node 22
  no acepta una carpeta). GitHub Actions corre lo mismo, más un chequeo de que
  los 10 idiomas tengan todas las claves de `en.json`.
- `omarchy plugin validate .` antes de publicar.

## Reglas que no se negocian

1. **Nunca crear eventos de prueba en el HEY real de Rodrigo.** Para probar:
   `demo true` (semana inventada, no lee ni escribe HEY ni el archivo de
   propuestas), `preview <fecha>` para fingir la hora, `setup missing|signedout`
   para ver la tarjeta de configuración, y los IPC `pick`, `zone`, `compose`
   para armar selecciones sin hacer clic. Al terminar: `demo false`,
   `preview ""` y `setup ""`. Las capturas en modo real muestran el calendario
   del usuario: borrarlas del scratchpad.
2. **Nunca presionar Confirm en una propuesta falsa** (un `proposals.json`
   inventado con `eventId` vacío): sin evento que mover, cae en crear uno real.
3. **Solo se borra un apartado si HEY, consultado en ese momento, lo tiene en
   un calendario Maybe** (`Model.releaseHolds`: `hey event week` de la semana
   del apartado, luego `delete`). Nunca decidir un borrado con lo que el widget
   tiene en memoria: si está en otro calendario, no está donde lo dejamos, o
   HEY no responde, no se borra. Al confirmar, primero se guarda el elegido y
   recién después se liberan los otros (`Model.confirmThenRelease`). Desde
   0.6.0, Confirm además lee primero la semana del elegido: si en HEY ya no es
   un apartado en Maybe a esa misma hora, no se edita nada. Un apartado que
   cambió de hora cuenta como "moved" y tampoco se borra. Esto vino
   de la revisión del marketplace de 0.5.0; los tests están en
   `tests/release.test.js`.
4. **No simular los atajos globales del usuario** (Super+Alt+C, Super+Alt+J)
   con wtype; lo rechazó. Escribir teclas dentro del panel ya abierto sí vale.
5. **El aviso antes de una reunión es visual, nunca una notificación** (la
   línea que se llena en los últimos 10 minutos y el brillo al empezar).
6. Todo texto que viene de HEY se muestra como `Text.PlainText`. Sin
   peticiones de red propias: todo pasa por el comando `hey` del usuario.
7. **Heyday nunca instala nada.** Si falta `hey` o la sesión, la tarjeta de
   configuración enlaza a hey.com y deja los comandos listos para copiar; el
   usuario los corre. (Decisión del usuario, 0.6.0: además evita sumar
   capacidades que el marketplace tenga que revisar.) El botón Sign in solo
   abre `hey auth login` en una terminal.
8. El envío o cualquier cambio en el marketplace (issues en
   `omacom/omarchy-plugin-marketplace`) se muestra completo al usuario y se
   hace **solo con su aprobación explícita**.

## Decisiones y por qué

- **Nombre e id.** "Heyday", id `io.github.lordyoyi.heyday` (permanente en el
  marketplace). Antes era `rodrigo.hey-calendar` en un repo privado; nunca se
  publicó con ese id, así que no hay migración para nadie más.
- **Una sola pantalla de semana, sin modos.** Elegir tiempo → ponerle nombre →
  verbo (Propose / Book / Block). Antes había modos separados para coordinar y
  para crear; el usuario pidió fusionarlos.
- **Las propuestas ocupan el tiempo.** Los apartados cuentan como ocupados en
  todas partes (horas libres, nuevas selecciones) y nunca aparecen como "la
  próxima reunión". Por defecto **no se liberan solos**; liberar a los 3 días o
  a la semana es opcional. Era el problema de fondo: ofrecer un horario a dos
  personas a la vez.
- **Dónde van los apartados:** al calendario Maybe propio actualizado más
  recientemente (`Model.holdCalendar`). Título entre signos de pregunta según el idioma (`hold.title`: "¿%1?", "%1?"); al confirmar se
  mueve con `hey event edit --calendar` a un calendario propio con el título
  real, y el resto se borra.
- **Liberar se siente instantáneo.** `hey event delete` primero busca el
  evento en todos los calendarios ±1 año (~5,7 s cada uno, sin flag para
  evitarlo). Por eso los borrados corren en paralelo (`Service.runAlongside`) y
  los apartados desaparecen de la vista al tiro (`goneIds`, `releasing`); lo
  que falle vuelve como propuesta. Desde 0.5.1 cada borrado espera además la
  lectura de su semana (una por semana, no por apartado), y al confirmar los
  borrados esperan a que el elegido se guarde: unos segundos más en terminar,
  pero en pantalla sigue siendo inmediato.
- **La carpeta de propuestas es privada** (700, archivo 600), y se corrige en
  cada arranque.
- **Si HEY todavía no muestra los apartados**, se dibujan desde la propuesta
  (`Model.withHolds`, ids `hold:<propuesta>:<n>`).
- **Otras zonas horarias:** por defecto la propia; el globo abre un buscador
  de ciudades (ES/EN, sin tildes, o cualquier zona IANA). El mensaje se escribe
  en la hora del otro con la propia al lado. Offsets con `date +%z` y `zdump`.
- **Días vacíos se muestran** ("nada agendado" + lo próximo): el usuario valora
  ver el espacio libre. Rechazó reemplazar un mañana vacío por el próximo día
  hábil.
- Emoji al inicio del título reemplaza el punto de color en la barra
  (`emoji: "hide"` lo quita). Colores de HEY por nombre → colores del tema.
- **Modo demo** existe para las capturas del README y para que alguien pruebe
  sin cuenta de HEY. Los eventos demo son inventados; las capturas se recortan
  a las tarjetas, **sin el fondo de pantalla** (es arte de terceros y el
  marketplace exige derechos sobre las imágenes).
- Licencia MIT, como Omarchy y el plugin oficial de HEY. README en inglés por
  el marketplace; este archivo en español.

## Trampas conocidas

- **Nunca reparentar un ítem a `QsWindow.window.contentItem`** (ni a otra
  ventana). Cuando un monitor se desconecta o se duerme, el shell libera la
  ventana antes que el widget, y al borrar el ítem Qt toca la ventana muerta:
  SIGSEGV en `derefWindow` y el shell se reinicia. Pasó con el glow en notro
  (06–07 dic, 3 crashes; arreglado en 0.5.2). Para dibujar sobre toda la
  barra, el ítem sigue siendo hijo del widget y se mueve con `mapToItem`.

- Datos de `hey event week --json`: los eventos de día completo vienen como
  duración cero a las 00:00Z; el mismo evento puede venir dos veces (dos
  calendarios) → se deduplica por título + hora; el link de la reunión puede
  estar en `join_link.url`, `url` o `location`.
- Hyprland aquí usa dispatch en Lua:
  `hyprctl dispatch 'hl.dsp.focus({ workspace = "9" })'`. El viejo
  `hyprctl dispatch workspace 9` falla.
- Capturas: en un workspace vacío, comprobando `hyprctl activeworkspace -j`
  justo antes de cada `grim`; si no, sale la terminal (privada) detrás.
- No correr `omarchy-pkg-add --help`: intenta sudo.
- **Los argumentos `bool` de IPC no sirven:** `omarchy-shell` convierte
  cualquier palabra en `true` ("false" incluido). Hasta 0.6.0 `demo false` no
  apagaba nada. Usar `string` y comparar el texto.
- El análisis de seguridad del marketplace marca `package-manager` por la línea
  `omarchy pkg add hey-cli` del README. Es documentación, no código; el bot
  mismo dice que no hay que cambiar nada. No reescribir el README para
  esquivarlo.

## Estado (2026-12-07)

- **0.6.0 publicada en `main` (bb7994d, 08 dic)**; `onboarding` apunta al
  mismo commit. Respuesta publicada en #17090 (08 dic). **Falta editar el
  issue** (línea de 0.6.0 en Maintainer notes) para que el bot valide
  bb7994d: el usuario aún no lo autoriza. Trae la tarjeta de configuración, el
  arreglo del hallazgo Medium de HANCORE sobre 0.5.1 (nada se lee ni escribe
  hasta verificar carpeta 700 / archivo 600, propios y sin enlaces:
  `Model.storageProblem`, `tests/storage.test.js`) y lo que encontró una
  revisión completa previa (07 dic): comando nulo = falla, Confirm revisa HEY
  antes de editar, calendarId nulo, apartados sin id se reconocen por hora y
  título, la expiración espera las semanas, se guarda aunque esté la demo, se
  reintenta la lista de calendarios, tabla de privacidad completa. Confirm y
  Release nuevos solo probados con el HEY falso de los tests (regla 1).

- **v0.5.2** publicada (087425e): arregla el crash del shell al desconectarse
  un monitor (glow reparentado a la ventana). Probado en notro: el glow se ve
  igual; el crash se confirma solo cuando el monitor vuelva a reconectarse.
  Comentado en omacom/omarchy#20320 (prometimos avisar si vuelve a pasar).
- **v0.5.1** publicada; repo público; CI en verde.
- **0.6.0 en la rama `onboarding`** (rebasada sobre 0.5.2, sin publicar en
  `main`): tarjeta de configuración (falta `hey` / sin sesión), probar la
  demo desde ahí, salir
  de la demo, arreglo de `demo false`. Probada en pantalla con `setup` y
  `demo`; lo que no se probó: el paso real de "sin hey" a "con hey" (no se
  desinstala nada del usuario) y el botón Copiar (mismo mecanismo que la
  tecla c). **El Zenbook corre esta rama** (la carpeta del plugin es el
  checkout). Plan: cuando el marketplace apruebe 0.5.1, unir a `main`, y pedir
  la verificación de la versión nueva con el formulario "Plugin verification"
  (opción newer upstream commit), mostrándoselo al usuario antes.
- Probado contra HEY real por el usuario (en 0.5.0): Propose, Release all,
  Confirm. **El camino nuevo de 0.5.1** (leer la semana antes de borrar,
  confirmar antes de liberar) solo está probado con un HEY falso en los tests:
  la próxima propuesta real del usuario es la prueba final.
- **Marketplace:** https://github.com/omacom/omarchy-plugin-marketplace/issues/17090.
  Un revisor (HANCORE-linux) dejó 3 hallazgos sobre 0.5.0 (borrado con la
  caché local, orden de confirmación, permisos de la carpeta) → etiqueta
  `needs-fixes`. Todos arreglados en 0.5.1 (commit 3ca0b5c); respuesta
  publicada y el issue editado (línea nueva en Maintainer notes) para que el
  bot vuelva a validar. La cola de workflows del marketplace estaba atrasada
  ~40 min. Falta: que el bot valide 3ca0b5c y que un maintainer aplique
  `approved-and-verified`. Si piden más cambios: arreglar en el repo y editar
  **ese mismo** issue, nunca abrir otro; mostrar al usuario antes de publicar.

## Ideas para después (ninguna comprometida)

- Un GIF corto de proponer → confirmar para el README.
- Tags/releases de GitHub por versión.
- README en español.
- Otros calendarios además de HEY (p. ej. un Google Calendar familiar).
- Responder propuestas desde el mensaje mismo (un link de reserva en vez de
  una lista copiada).
