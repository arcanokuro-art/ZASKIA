# ZASKIA — Desarrollo de una plataforma integral de inteligencia artificial local

## 1. Identificación del proyecto

- **Nombre:** ZASKIA.
- **Desarrollador:** Zaskar Startup.
- **Repositorio:** https://github.com/arcanokuro-art/ZASKIA
- **Rama de desarrollo identificada:** `develop/flutter-ui-v0.1`.
- **Última versión auditada:** 0.19.3+30.
- **Idioma oficial y predeterminado:** Español.
- **Framework principal:** Flutter.

## 2. Objetivo principal

Continuar el desarrollo de ZASKIA para convertirlo en una plataforma integral de inteligencia artificial local, incorporando en un único programa las capacidades de un ejecutor de modelos y un agente autónomo.

Tomar como referencias tecnológicas:

- Jan Desktop.
- Jan Agent.
- Hermes Agent.
- Ollama.
- LM Studio.
- llama.cpp.
- ChatGPT Work.

ZASKIA deberá mantener su propia identidad, arquitectura, interfaz gráfica e independencia tecnológica.

No se pretende crear una copia de estos programas, sino estudiar sus soluciones, aprovechar componentes compatibles y desarrollar una plataforma propia.

## 3. Reglas obligatorias de desarrollo

1. No reconstruir ZASKIA desde cero.
2. No eliminar funcionalidades existentes sin autorización.
3. No reemplazar Flutter como framework principal.
4. No modificar innecesariamente la identidad visual.
5. No introducir lenguajes de programación sin una necesidad técnica demostrada.
6. No duplicar motores de inferencia ni modelos descargados.
7. No depender obligatoriamente de servicios externos.
8. No utilizar Termux como dependencia en Android.
9. No incorporar código de terceros sin verificar su licencia.
10. No presentar funcionalidades simuladas como funcionalidades terminadas.
11. No reducir la compatibilidad con dispositivos que actualmente funcionan.
12. No eliminar configuraciones, conversaciones, asistentes, proyectos ni modelos existentes durante las actualizaciones.
13. Mantener el desarrollo modular, escalable y multiplataforma.
14. Implementar pruebas automatizadas para cada componente nuevo.
15. No realizar cambios de licencia del código propio sin autorización de Zaskar Startup.

## 4. Lenguajes de programación

Mantener los siguientes lenguajes como base tecnológica del proyecto.

### Lenguajes fundamentales

| Lenguaje | Responsabilidad |
|---|---|
| Dart | Interfaz, lógica, coordinación de agentes, conversaciones y administración de recursos. |
| C | Integraciones nativas y componentes de bajo nivel. |
| C++ | Inferencia, procesamiento y optimización de hardware. |
| Kotlin | Integraciones nativas con Android. |

### Lenguajes complementarios

| Lenguaje | Responsabilidad |
|---|---|
| Swift | Integraciones específicas de macOS y futuro soporte de iOS. |
| Python | Automatización, pruebas y herramientas especializadas cuando sean necesarias. |
| Go | Compatibilidad con Ollama como motor externo. |
| Bash | Compilación, instalación y distribución en Linux y macOS. |
| PowerShell | Compilación, instalación y distribución en Windows. |

### Tecnologías complementarias

- Flutter.
- SQLite y SQL, si la arquitectura de almacenamiento lo requiere.
- JSON.
- YAML.
- CMake.
- Gradle.
- Markdown.
- MCP.
- GitHub Actions.

No incorporar Rust, JavaScript, TypeScript, C#, PHP, Ruby, Lua u otros lenguajes al núcleo sin justificar técnicamente su necesidad.

No es obligatorio utilizar todos los lenguajes complementarios desde la primera implementación.

## 5. Fase 0 — Auditoría científica, técnica y legal

Antes de modificar el código:

1. Inspeccionar todas las ramas activas del repositorio.
2. Identificar la versión más reciente y estable.
3. Revisar la arquitectura completa de ZASKIA.
4. Identificar dependencias directas y transitivas.
5. Revisar motores de inferencia.
6. Revisar administración de memoria.
7. Revisar compatibilidad de hardware.
8. Revisar conversaciones y asistentes.
9. Revisar documentos y espacios de trabajo.
10. Revisar almacenamiento, actualizaciones y desinstalación.
11. Ejecutar las pruebas existentes.
12. Identificar errores, duplicaciones y deuda técnica.
13. Registrar el estado inicial de rendimiento.
14. Identificar las funcionalidades que pueden reutilizarse.
15. Elaborar un informe de auditoría.

### Repositorios de referencia

- https://github.com/janhq/jan
- https://docs.jan.ai/agent
- https://github.com/NousResearch/hermes-agent
- https://github.com/ollama/ollama
- https://github.com/ggml-org/llama.cpp
- https://github.com/Comfy-Org/ComfyUI

Localizar el código fuente oficial de Jan Agent y verificar su licencia antes de reutilizar cualquier componente.

### Auditoría de licencias

Verificar las licencias de las revisiones exactas utilizadas.

Prestar especial atención a:

- MIT.
- Apache 2.0.
- BSD.
- GPL.
- LGPL.
- AGPL.
- Licencias específicas de modelos de inteligencia artificial.
- Dependencias transitivas.
- Restricciones de redistribución comercial.
- Derechos sobre marcas y recursos gráficos.

Preparar un inventario de componentes, versiones, licencias y obligaciones.

Crear o actualizar:

- `docs/ARCHITECTURE_AUDIT.md`
- `docs/LICENSE_AUDIT.md`
- `THIRD_PARTY_NOTICES.md`
- Directorio `licenses/`.
- Inventario SBOM.

No seleccionar unilateralmente una licencia para el código propio de ZASKIA.

## 6. Arquitectura unificada

ZASKIA deberá funcionar como una sola aplicación con dos modos principales:

- Modo Chat.
- Modo Agente.

Ambos deberán compartir:

- Motor de inferencia.
- Biblioteca de modelos.
- Modelos descargados.
- Administración de memoria.
- Configuraciones.
- Asistentes personalizados.
- Conversaciones.
- Documentos.
- Proyectos.
- Sistema de permisos.
- Diagnósticos.
- Actualizaciones.

### Arquitectura conceptual

```text
ZASKIA
│
├── Flutter UI
│   ├── Chat
│   └── Agent
│
├── ZASKIA Core
│   ├── Session Manager
│   ├── Resource Manager
│   ├── Task Manager
│   └── Capability Registry
│
├── ZASKIA Inference
│   ├── llama.cpp
│   ├── Ollama
│   └── Additional Providers
│
├── ZASKIA Agent
│   ├── Planner
│   ├── Executor
│   ├── Verifier
│   ├── Skills
│   └── Subagents
│
├── ZASKIA Tools
│   ├── Files
│   ├── Terminal
│   ├── Documents
│   ├── Browser
│   ├── GitHub
│   ├── MCP
│   └── Multimedia
│
├── ZASKIA Memory
│   ├── Conversations
│   ├── Persistent Memory
│   ├── Project Memory
│   └── Knowledge Retrieval
│
├── ZASKIA Security
│   ├── Permissions
│   ├── Sandbox
│   ├── Confirmations
│   └── Audit Logs
│
└── ZASKIA Platform
    ├── Android
    ├── Linux
    ├── Windows
    └── macOS
```

Esta estructura es conceptual. Adaptarla a los componentes existentes y evitar crear módulos redundantes.

## 7. Fase 1 — Núcleo compartido de inferencia

Desarrollar una capa común de inferencia que permita utilizar un mismo modelo desde ambos modos.

Implementar:

- Administración centralizada de modelos.
- Carga y descarga de modelos en memoria.
- Generación de texto mediante streaming.
- Cancelación de inferencia.
- Administración de contexto.
- Control de tokens.
- Control de hilos.
- Detección de capacidades del modelo.
- Compatibilidad con llamadas a herramientas.
- Salidas estructuradas.
- Administración de solicitudes concurrentes.
- Liberación automática de memoria.
- Recuperación ante errores.

Evitar cargar dos copias del mismo modelo únicamente porque el usuario cambie de modo.

Conservar la compatibilidad existente con llama.cpp y Ollama.

## 8. Fase 2 — Modo Chat

Conservar y mejorar todas las funcionalidades existentes del sistema de conversaciones.

El modo Chat deberá permitir:

- Conversaciones con modelos locales.
- Conversaciones con modelos externos opcionales.
- Historial.
- Asistentes personalizados.
- Adjuntar archivos.
- Consultar documentos con citas verificables.
- Generar código.
- Generar y editar imágenes mediante motores compatibles.
- Generar contenido multimedia mediante motores compatibles.
- Exportar conversaciones.
- Administrar proyectos.
- Seleccionar modelos.
- Configurar parámetros de inferencia.

No activar herramientas con efectos sobre el dispositivo sin permisos correspondientes.

## 9. Fase 3 — Sistema de herramientas

Crear un sistema modular y extensible de herramientas.

Cada herramienta deberá declarar:

- Identificador.
- Nombre.
- Descripción.
- Parámetros.
- Esquema de entrada.
- Esquema de salida.
- Plataformas compatibles.
- Permisos necesarios.
- Nivel de riesgo.
- Tiempo máximo de ejecución.
- Capacidad de cancelación.

Validar los argumentos antes de ejecutar cualquier herramienta.

Implementar adaptadores para modelos que admitan llamadas nativas a herramientas y salidas estructuradas.

No ejecutar texto arbitrario generado por el modelo como si fuera una instrucción confiable.

## 10. Fase 4 — Modo Agente

Desarrollar un agente propio de ZASKIA, integrado en Dart y conectado con el núcleo de inferencia.

El agente deberá ser capaz de:

- Comprender objetivos.
- Dividir objetivos en tareas.
- Elaborar planes.
- Seleccionar herramientas.
- Ejecutar acciones autorizadas.
- Analizar resultados.
- Detectar errores.
- Corregir errores.
- Verificar resultados.
- Reanudar tareas interrumpidas.
- Entregar resultados finales.

### Ciclo de ejecución

```text
Objetivo
   ↓
Planificación
   ↓
Selección de herramienta
   ↓
Validación de permisos
   ↓
Ejecución
   ↓
Evaluación del resultado
   ↓
Verificación
   ↓
Finalización o nueva iteración
```

Incorporar límites de iteraciones, tiempo, memoria y consumo de tokens.

El agente deberá detenerse cuando no pueda continuar de manera segura o fiable.

## 11. Fase 5 — Seguridad y permisos

La seguridad deberá desarrollarse desde las primeras fases, antes de habilitar herramientas que produzcan efectos sobre el dispositivo.

Implementar:

- Permisos por herramienta.
- Permisos por proyecto.
- Permisos por carpeta.
- Confirmaciones de acciones sensibles.
- Aislamiento de procesos cuando la plataforma lo permita.
- Restricciones de acceso a archivos.
- Protección de credenciales.
- Protección contra inyección de instrucciones desde documentos y páginas web.
- Registro de acciones.
- Cancelación inmediata.
- Límites de recursos.
- Revocación de permisos.
- Recuperación ante errores.

El agente no deberá obtener acceso ilimitado al sistema operativo de manera predeterminada.

No solicitar privilegios de administrador o root sin una necesidad explícita y autorización del usuario.

## 12. Fase 6 — Archivos y espacios de trabajo

Ampliar el sistema de proyectos existente.

El agente deberá poder, dentro de los permisos concedidos:

- Crear archivos.
- Leer archivos.
- Modificar archivos.
- Crear carpetas.
- Organizar documentos.
- Buscar información.
- Analizar proyectos.
- Generar documentos.
- Comparar versiones.
- Preparar resultados descargables.

Implementar mecanismos de respaldo y recuperación de cambios cuando sea posible.

## 13. Fase 7 — Terminal y programación

Permitir que ZASKIA funcione como agente de programación.

Capacidades objetivo:

- Crear proyectos de software.
- Escribir código.
- Modificar código.
- Analizar repositorios.
- Detectar errores.
- Ejecutar pruebas.
- Compilar programas.
- Administrar dependencias.
- Trabajar con Git.
- Integrarse con GitHub.
- Preparar pull requests.
- Documentar proyectos.

En Android, implementar herramientas compatibles con las restricciones del sistema operativo sin depender de Termux.

No prometer las mismas capacidades de terminal en Android que en sistemas operativos de escritorio.

## 14. Fase 8 — Memoria persistente

Desarrollar un sistema de memoria local compartido entre Chat y Agent.

Incorporar:

- Memoria de corto plazo.
- Memoria de largo plazo.
- Memoria de conversaciones.
- Memoria de proyectos.
- Preferencias del usuario.
- Historial de tareas.
- Recuperación de conocimientos.
- Búsqueda semántica cuando sea viable.
- Exportación de memoria.
- Eliminación de memoria.
- Administración del espacio utilizado.

La memoria deberá permanecer bajo control del usuario.

No enviar información privada a servicios externos sin autorización.

## 15. Fase 9 — Integración MCP

Implementar compatibilidad progresiva con Model Context Protocol.

Permitir conectar herramientas y servicios externos mediante una arquitectura modular.

Incorporar:

- Registro de servidores MCP.
- Descubrimiento de herramientas.
- Administración de conexiones.
- Validación de permisos.
- Configuración individual.
- Cancelación de solicitudes.
- Control de acceso.
- Registro de actividad.

La disponibilidad de servidores MCP dependerá de la plataforma y del transporte utilizado.

## 16. Fase 10 — Habilidades reutilizables

Desarrollar un sistema de habilidades que permita reutilizar procedimientos.

Ejemplos:

- Programación.
- Investigación.
- Análisis de documentos.
- Redacción.
- Organización de archivos.
- Administración de proyectos.
- Procesamiento multimedia.
- Automatización.

Permitir crear, editar, importar, exportar, activar y desactivar habilidades.

Las habilidades no podrán ampliar sus propios permisos automáticamente.

## 17. Fase 11 — Subagentes

Implementar un sistema opcional de subagentes especializados.

Ejemplos:

- Agente investigador.
- Agente programador.
- Agente verificador.
- Agente documental.
- Agente analista.
- Agente multimedia.

El agente principal podrá delegar tareas y reunir resultados.

Priorizar la ejecución secuencial en dispositivos con recursos limitados.

Habilitar ejecución paralela únicamente cuando el hardware y el motor de inferencia lo permitan.

No cargar múltiples modelos innecesariamente.

## 18. Fase 12 — Automatizaciones

Implementar automatizaciones opcionales.

Capacidades objetivo:

- Tareas programadas.
- Tareas recurrentes.
- Procesamiento de documentos.
- Flujos de trabajo.
- Seguimiento de proyectos.
- Ejecución condicionada por eventos compatibles.
- Notificaciones.
- Reanudación de tareas.

Respetar las restricciones de ejecución en segundo plano de cada sistema operativo.

## 19. Fase 13 — Compatibilidad y optimización de hardware

ZASKIA deberá aspirar a funcionar desde dispositivos con 4 GB de RAM hasta estaciones de trabajo de alto rendimiento.

### Fabricantes y arquitecturas objetivo

- Intel.
- AMD.
- NVIDIA.
- Apple Silicon.
- Qualcomm Snapdragon.
- MediaTek Dimensity.
- MediaTek Helio.
- Samsung Exynos.
- Google Tensor.
- HiSilicon Kirin.
- Unisoc.
- NVIDIA Tegra.
- NVIDIA Grace.

### Arquitecturas de procesamiento

- x86-64.
- ARM64.
- Otras arquitecturas únicamente cuando exista soporte verificable.

### Perfiles adaptativos

| RAM instalada | Perfil objetivo |
|---|---|
| 4 GB | Chat y agente básico con modelos pequeños. |
| 6 GB | Chat y agente ligero. |
| 8 GB | Chat y agente intermedio. |
| 12 GB | Agente intermedio ampliado. |
| 16 GB | Agente avanzado según modelo y hardware. |
| 24 GB | Agente avanzado con mayor contexto. |
| 32 GB | Agente avanzado y subagentes según recursos. |
| 64 GB o más | Estaciones de trabajo y tareas de mayor complejidad. |

Estos perfiles son objetivos de diseño, no garantías de rendimiento.

Realizar mediciones reales antes de declarar compatibilidad.

Optimizar:

- Consumo de RAM.
- Consumo de VRAM.
- Tiempo de carga.
- Tiempo hasta el primer token.
- Tokens por segundo.
- Temperatura.
- Consumo energético.
- Contexto.
- Almacenamiento.
- Procesos en segundo plano.

Conservar el funcionamiento mediante CPU cuando no exista aceleración compatible.

## 20. Plataformas oficiales

Desarrollar y mantener progresivamente:

| Plataforma | Distribución objetivo |
|---|---|
| Android | APK y AAB. |
| Linux | DEB y formatos adicionales según viabilidad. |
| Windows | Instalador y versión portable. |
| macOS | Aplicación e instalador compatible. |

Considerar iOS como plataforma futura, sin comprometer el desarrollo de las plataformas principales.

## 21. Identidad visual

Conservar la identidad visual oficial de ZASKIA.

### Colores oficiales

| Color | HEX |
|---|---|
| Negro obsidiana | `#090D16` |
| Blanco puro | `#FFFFFF` |
| Azul cian eléctrico | `#00A3FF` |

Mantener:

- Diseño minimalista.
- Apariencia tecnológica.
- Interfaz profesional.
- Distribución limpia.
- Tema claro.
- Tema oscuro.
- Adaptación a pantallas pequeñas y grandes.
- Accesibilidad.

Conservar los recursos gráficos oficiales existentes.

No redibujar logotipos ni cambiar la identidad visual sin autorización.

Incorporar un selector de Modo Chat y Modo Agente integrado en la interfaz existente, evitando duplicar menús y ocupar espacio innecesariamente.

## 22. Internacionalización

Mantener los siguientes idiomas:

1. Español — oficial y predeterminado.
2. Inglés.
3. Chino.
4. Coreano.
5. Japonés.
6. Francés.

Todos los módulos nuevos deberán utilizar el sistema de internacionalización existente.

No incorporar textos de interfaz directamente en el código sin mecanismos de traducción.

## 23. Fase 14 — Pruebas y distribución

Utilizar GitHub Actions para automatizar compilaciones y pruebas.

Conservar los flujos existentes y ampliarlos progresivamente.

Realizar:

- Pruebas unitarias.
- Pruebas de integración.
- Pruebas de interfaz.
- Pruebas de inferencia.
- Pruebas de herramientas.
- Pruebas de agentes.
- Pruebas de permisos.
- Pruebas de seguridad.
- Pruebas de memoria.
- Pruebas de rendimiento.
- Pruebas de migración de datos.
- Pruebas de instalación.
- Pruebas de actualización.
- Pruebas de desinstalación.

Generar artefactos descargables para las plataformas que puedan compilarse correctamente.

No declarar una compilación exitosa sin comprobar el resultado real de GitHub Actions.

## 24. Criterios de aceptación

La integración inicial de Chat y Agent se considerará funcional cuando:

1. Ambos modos estén disponibles dentro de una sola aplicación.
2. Ambos puedan utilizar un mismo modelo compatible.
3. El cambio de modo no requiera descargar nuevamente el modelo.
4. Las conversaciones existentes se conserven.
5. El agente pueda completar tareas reales utilizando herramientas.
6. El agente solicite permisos cuando corresponda.
7. Las tareas puedan cancelarse.
8. Los resultados puedan verificarse.
9. El sistema funcione sin conexión para las tareas estrictamente locales.
10. Las funciones existentes no presenten regresiones críticas.
11. Las pruebas automatizadas correspondientes sean satisfactorias.
12. Existan compilaciones verificadas para las plataformas trabajadas.
13. Las obligaciones de licencias estén documentadas.

## 25. Metodología de trabajo

Trabajar directamente sobre el repositorio oficial de ZASKIA.

Antes de modificar código:

- Confirmar la rama de desarrollo vigente.
- Identificar el último commit estable.
- Crear una rama de trabajo para la integración Chat + Agent.
- Registrar el estado inicial.
- Elaborar el plan de implementación.

Durante el desarrollo:

- Realizar cambios incrementales.
- Crear commits descriptivos.
- Ejecutar pruebas después de cada componente.
- Corregir errores encontrados.
- Documentar decisiones arquitectónicas.
- Preparar pull requests revisables.
- No sobrescribir ramas protegidas.
- No realizar publicaciones comerciales sin autorización.

Mantener un documento de seguimiento con las fases completadas, pendientes, bloqueadas y verificadas.

## 26. Instrucción final para ChatGPT Work

Comienza inmediatamente con la auditoría completa del repositorio de ZASKIA.

No te limites a presentar propuestas, recomendaciones, ejemplos de código o diseños conceptuales. Una vez completada la auditoría y verificadas las condiciones técnicas y legales, continúa con la implementación real de las fases descritas.

Trabaja de manera progresiva, conservando las funcionalidades existentes.

Prioriza la estabilidad, seguridad, rendimiento, compatibilidad y facilidad de uso.

Si encuentras un problema técnico, investígalo, documenta su causa y busca una solución compatible con la arquitectura.

Continúa trabajando mientras existan tareas autorizadas que puedan ejecutarse de manera segura y verificable. Si encuentras un bloqueo que requiera credenciales, decisiones legales, autorización adicional o pruebas físicas de hardware, informa del bloqueo sin inventar resultados.

El objetivo final es transformar ZASKIA en una plataforma integral de inteligencia artificial local que combine las capacidades de conversación, ejecución de modelos, agentes autónomos, herramientas y espacios de trabajo dentro de un único software.

**ZASKIA — Desarrollado por Zaskar Startup.**