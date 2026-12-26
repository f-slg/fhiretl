# fhiretl

**Flujos de datos FHIR transaccionales y reproducibles en R.**

[English](README.md) · [Hoja de ruta](ROADMAP.md) · [Seguridad](SECURITY.md)

**Versión de desarrollo 0.0.0.9000.** Aún no publicada en CRAN ni validada para
uso clínico en producción.

## Propósito

fhiretl organiza la extracción, transformación y carga alrededor de
ViewDefinitions portables (SQL on FHIR). No duplica FHIRPath: reutiliza la API
pública de [fhirviews](https://github.com/f-slg/fhirviews) >= 0.5.1. La
construcción de recursos será responsabilidad de fhirbuild, proyecto
complementario que no es una dependencia de esta versión.

```mermaid
flowchart LR
    A["NDJSON local R4"] --> B["Validación de entrada + SHA-256"]
    C["ViewDefinition tipada"] --> D["Evaluación estricta por bloques"]
    B --> D
    D --> E["Tabla temporal SQLite"]
    E --> F["Reconciliación y publicación atómica"]
    F --> G["Tabla + checkpoint"]
```

## Inicio rápido

```r
install.packages(c("pak", "RSQLite"))
pak::pak("f-slg/fhiretl")
library(fhiretl)
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
archivo <- system.file("extdata", "patients.ndjson", package = "fhiretl")
vista <- system.file("extdata", "patients-view.json", package = "fhiretl")
etl_run(archivo, vista, con, "pacientes", batch_size = 2L)
DBI::dbReadTable(con, "pacientes")
etl_checkpoint(con, "pacientes")
etl_run(archivo, vista, con, "pacientes", batch_size = 2L)$status # unchanged
DBI::dbDisconnect(con)
```

Se publican datos sintéticos en una tabla SQLite. Cada columna de la vista
necesita un tipo primitivo escalar. La entrada se procesa por lotes; se
comprueban objetos JSON y huellas SHA-256, y se reconcilian recursos y filas.
La tabla y su manifiesto se confirman en la misma transacción. Un fallo
revierte todo; la repetición idéntica no duplica filas. Una instantánea
distinta requiere `replace = TRUE` y el destino debe estar gestionado por
fhiretl. No se sobrescriben tablas externas.

La identidad conserva hashes de los archivos en su orden original, de la
vista, versiones y tamaño de lote. El manifiesto actual no contiene rutas ni
recursos, pero sus huellas también pueden ser sensibles. Conserva las fuentes
y definiciones de forma autorizada.

## Alcance y límites

- NDJSON local y gzip; SQLite; columnas primitivas; instantáneas completas.
- No hay aún ingesta Bulk Data o REST, escrituras remotas, recuperación de
  offsets, upserts incrementales, cuarentena por fila ni otros destinos.
- El motor rechaza valores no compatibles con el contrato; no sustituye
  validación de perfiles clínicos o terminológica. Se rechazan Bundle,
  arrays y cadenas como entradas de una línea.
- No se deduplican recursos arbitrariamente: una vista puede generar varias
  filas legítimas. Decimal en SQLite REAL es aproximado; fechas parciales
  permanecen como texto.
- Usa una conexión SQLite dedicada y entradas inmutables durante la carga.
  No modifiques tablas administradas externamente. La comprobación de
  integridad compara esquema y conteo, no todas las posibles mutaciones.
- No guardes información clínica, secretos ni bases en GitHub. Utiliza los
  datos ficticios incluidos.

La matriz de CI comprueba R en Linux, Windows y macOS y evita subir
artefactos de compilación. Las pruebas son evidencia una vez ejecutadas con
éxito; no equivalen a un piloto externo ni a certificación.

Referencias: [FHIR R4](https://hl7.org/fhir/R4/) · [SQL on FHIR](https://sql-on-fhir.org/) · [Bulk Data](https://hl7.org/fhir/uv/bulkdata/).

Autor: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522).

## Compatibilidad candidata: puerta de pruebas para 143 tipos

La rama de desarrollo **compat/fhirviews-0.7** apunta al [commit exacto de
fhirviews](https://github.com/f-slg/fhirviews/tree/672ada20e29a878cd34ea05a5efcc4d6674c1f09)
672ada20e29a878cd34ea05a5efcc4d6674c1f09 del PR #49 (versión de desarrollo 0.6.0.9000, candidata a 0.7).
La dependencia sigue siendo fhirviews >= 0.5.1; no se añade una dependencia
experimental fija a DESCRIPTION. Una CI independiente de la rama instala ese
SHA, verifica la revisión instalada y ejecuta la comprobación del paquete,
sin artefactos ni caché. La ruta ordinaria de CRAN en tres sistemas permanece.

Se congelan los 143 nombres concretos del registro R4 candidato. Para cada
tipo se generan objetos sintéticos con id y meta.versionId, más un objeto
de tipo distinto. Se comprueba el flujo real ViewDefinition tipada → SQLite
→ checkpoint → repetición idéntica, y se compara el registro dinámico cuando
la versión instalada lo expone. Una prueba adicional sobre una Observación
comprueba filtro, referencia y valor Quantity. Esto constituye una **puerta de
pruebas básica de proyección y persistencia para 143 tipos**, no certificación
de perfiles, validación clínica de cada recurso, campos completos,
construcción ni mapeo inverso. Los resultados deben verificarse mediante CI.
Si fhirviews registra un SHA Git exacto, queda incorporado a la identidad y
manifiesto de fhiretl; las versiones publicadas sin SHA conservan el contrato
anterior.

## Hacia la integración de múltiples orígenes con FHIR

El [ADR 0001](docs/adr/0001-multisource-to-fhir.md) define la arquitectura y
las pruebas por conector: Oracle, PostgreSQL, SQL Server, MySQL, MariaDB,
SQLite, DuckDB y MongoDB, incluyendo precisión, checkpoints y reconciliación.
El nuevo prototipo experimental etl_stream_dbi() devuelve por defecto un plan
sin ejecutar SQL; con autorización explícita permite consultas SELECT con
parámetros enlazados y lectura acotada por bloques. Se incorporan pruebas
sintéticas de SQLite, sin afirmar soporte verificado para los otros motores.
La entrega FHIR futura delegará el mapeo a fhirbuild y el cliente al paquete
fhirviews. En este prototipo no se implementan escrituras remotas a FHIR.
