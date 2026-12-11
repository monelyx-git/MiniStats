# MiniStats

Stats minimalistas de la Mac en la barra de menú: **CPU, RAM, disco y red**. Un solo archivo Swift, sin dependencias.

```
 CPU    RAM    SSD    ↑ 3.5K
 8%     16G    384G   ↓ 10K
```

Al hacer clic se abre un panel con el detalle:

- **CPU**: uso, historial de los últimos ~80 s y división usuario / sistema.
- **Memoria**: usada / total, con desglose (apps, fijada, comprimida).
- **Disco**: usado / total y espacio libre.
- **Red**: velocidad de bajada y subida con historial, y total transferido en la sesión.
- Tiempo encendida, acceso al Monitor de Actividad y botón para salir.

Se adapta a modo claro/oscuro, no tiene ícono en el Dock y consume muy poco (~3 % de un núcleo).

## Requisitos

- macOS reciente (Apple Silicon o Intel)
- Command Line Tools de Xcode (`xcode-select --install`)

## Compilar e instalar

```bash
./build.sh
cp -R MiniStats.app /Applications/
open /Applications/MiniStats.app
```

Para que abra al iniciar sesión: **Configuración del Sistema → General → Elementos de inicio**.

## Personalizar

Todo está en [`MiniStats.swift`](MiniStats.swift):

- `Renderer`: tamaños de letra y espaciado de la barra.
- `DetailView`: diseño del panel de detalle.
- `AppDelegate`: intervalo de actualización (2 s) y posición del panel.

Después de cualquier cambio, vuelve a correr `./build.sh`.
