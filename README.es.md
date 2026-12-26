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
