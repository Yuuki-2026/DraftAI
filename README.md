# DraftAI · Beta

Apuntes con texto, imágenes y archivos, organizados en carpetas. Edita con formato, añade temas y exporta tus notas.

**Versión en pruebas; puede contener errores.** Android 8.0 o superior.

[Descargar beta 11.1 para Android](https://github.com/Yuuki-2026/DraftAI/releases/tag/v0.2.3-beta.11.1)

**Instalación.** Puedes instalar la beta 11.1 sobre las betas 5 a 11 y conservar tus apuntes. La beta 4 tiene otra firma y requiere una instalación limpia. Desinstalar la beta 4 borra sus apuntes locales.

- Guardado manual con aviso al salir.
- Temas con fecha y selección de contenido para resúmenes.
- Mejora de texto, contenido por foto o PDF y cuestionarios de 1 a 10 preguntas.
- Análisis de grabaciones cortas en Android con OpenAI.
- Etiquetas por apunte y filtros rápidos en Inicio.
- Notas cifradas en el dispositivo y recuperación de copias ZIP.

Google inicia sesión con Firebase Authentication. Cada cuenta y el perfil Invitado usan una bóveda cifrada local independiente. Al entrar con Google, puedes trasladar los apuntes de Invitado tras confirmar; se verifica la copia antes de retirar el original. Las notas todavía no se sincronizan con la nube y permanecen en este teléfono. La app empieza vacía; Perfil → Biblioteca de prueba permite cargar ejemplos opcionales.

En **Perfil → Conectar IA**, Invitado y las cuentas Google pueden usar su propia clave de OpenAI, Claude, Gemini o un servidor compatible. El proveedor establece su cuota y tarifas.

[Configuración](docs/CONFIGURATION.md) · [Desarrollo](docs/PROGRESS.md)

Flutter 3.47.2 · Dart 3.13.2 · Java 17 · Android API 26–36. iOS 15 preparado, sin validar.
