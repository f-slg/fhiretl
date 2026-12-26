# fhiretl

**Flujos FHIR transaccionales de análisis y construcción offline en R.**
[English](README.md) · [Hoja de ruta](ROADMAP.md) · [Seguridad](SECURITY.md)

**Candidato de desarrollo 0.2.0.9000**. No es una versión publicada en CRAN,
ni un producto clínicamente certificado ni listo para producción.
Reutiliza fhirviews para ViewDefinitions/FHIRPath/cliente FHIR y fhirbuild
para grafos explícitos de recursos; fhiretl orquesta las fuentes,
instantáneas, límites y reconciliación.

## Inicio rápido

Instala las revisiones exactas indicadas en el [README inglés](README.md)
en una biblioteca R independiente. Para el ejemplo local sintético:

```r
library(fhiretl)
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
archivo <- system.file("extdata", "patients.ndjson", package = "fhiretl")
vista <- system.file("extdata", "patients-view.json", package = "fhiretl")
etl_run(archivo, vista, con, "pacientes")$status # committed
DBI::dbReadTable(con, "pacientes")
etl_checkpoint(con, "pacientes")
etl_run(archivo, vista, con, "pacientes")$status # unchanged
DBI::dbDisconnect(con)
```

La publicación SQLite y el checkpoint se confirman en la misma transacción.
El hash tipado detecta mutaciones aunque el esquema y el conteo coincidan.
Los checkpoints anteriores sin hash compatible requieren reconstrucción en
una tabla nueva. **SQLite REAL utiliza binario64; no conserva precisión decimal
lexical exacta**.

## Fuentes probadas

| Motor | Configuración sintética verificada |
|---|---|
| SQLite | RSQLite, extracción y destino analítico transaccional |
| PostgreSQL | 16.8, RPostgres; lectura parametrizada y prueba 1k/10k |
| DuckDB | 2.0.1, BIGINT/DECIMAL explícitos como texto |
| MariaDB | 11.4.5, RMariaDB 1.4.0 |
| MySQL | Community 8.4.5, RMariaDB 1.4.0; distinto de MariaDB |
| MongoDB | 7.0.16, mongolite 4.1.0; proyección documental estricta |
| ClickHouse | 26.8.76.5 + ODBC oficial 1.7.0 / R odbc 1.7.2; SELECT estático, UInt64/Decimal128, límites y replay; parámetros no probados |
| H2 | 2.5.252 embebido en memoria; estrategia explícita `h2-rjdbc`, versiones exactas RJDBC/rJava/DBI/Java, parámetros y proyecciones de texto. No implica soporte genérico JDBC. |
| Oracle / SQL Server | Pendientes; no verificados |

La matriz estática `etl_source_registry()` / `etl_source_plan()` distingue
32 rutas: 8 fuentes DB probadas, 2 archivos de previsualización, 1 archivo analítico, 21 planificadas.
No conecta ni autoriza ejecución. [Matriz y evidencia](docs/connector-registry.md).

Las interfaces `etl_stream_dbi()`, `etl_preview_fhir()` y
`etl_preview_mongo()` leen únicamente tras consentimiento explícito
(`dry_run = FALSE`), usando consultas revisadas, permisos de solo lectura
y límites de filas/campo/documento/lote/total. El lector ya recibió el lote
antes del control de bytes; no se garantiza un máximo absoluto de memoria.
La salida FHIR es una colección offline. Mongo no aplana documentos
arbitrarios ni convierte silenciosamente números, y aún no distingue todos
los envoltorios BSON de subdocumentos literales.

El conjunto de pruebas verifica elementos comunes de 143 tipos R4 mediante
ViewDefinition y SQLite; no todos los elementos ni perfiles clínicos.

## Destino experimental y laboratorio HAPI

`etl_transaction_preview()` es revisión offline; su ejecución de prueba
está bloqueada para servidores reales y limitada a un mock sintético de
loopback con controles adicionales. Nunca reintenta POST automáticamente.

Los laboratorios separados emplearon HAPI 8.12.0 desechable, grafo fhirbuild,
cliente fhirviews y extracción fhiretl: [prueba de dos recursos](https://github.com/f-slg/fhiretl/actions/runs/51973637528)
y [cohorte de vigilancia e inmunización](https://github.com/f-slg/fhiretl/actions/runs/51974335800).
No representan conformidad con guías de OMS/Ecuador, casos confirmados,
incidencia ni cobertura real. Los scripts se incluyen sin relanzar HAPI de
forma automática en el CI consolidado.

## Límites institucionales

No se habilitan escrituras de producción, Bulk Data, replicación incremental,
identidades entre instituciones, cuarentena por registro o validación completa
de perfiles/terminología. El manifiesto y sus huellas pueden ser sensibles;
no incluyas datos clínicos, secretos o bases reales en GitHub.
Consulta los [ADR técnicos](docs/adr/) y la hoja de ruta.

Autor: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522) · MIT

## Guía de uso detallada

El [README inglés](README.md#public-api) incluye ejemplos de interfaz para
SQLite, PostgreSQL, MongoDB, ClickHouse estático y H2 embebido con estrategia
explícita. Los ejemplos usan conexiones de prueba proporcionadas por el
usuario; no incluyen credenciales ni conectan a una institución. El registro
de 32 rutas separa ocho fuentes DB probadas, dos rutas CSV/Parquet, una ruta NDJSON y 21 pendientes.
Los límites de campo, documento, lote y volumen acumulado se comprueban tras
la lectura por el driver y antes de acumular el grafo; no limitan toda la
memoria. HAPI es un laboratorio separado, no transporte de producción; Helios
es una referencia potencial, no integración verificada.

La [preparación técnica CRAN](docs/cran-preflight.md) construye el tarball y
ejecuta R CMD check --as-cran con dependencias fijadas en staging. No implica
envío ni aceptación. fhircore/fhirbuild aún son candidatos fuera de CRAN;
deben resolverse dependencias, versión final y pruebas en varias plataformas.

La prueba dedicada R4 compara catálogos exactos y verifica proyección común
id/versión y replay de los 143 tipos ordinarios; Bundle/Binary/Parameters tienen
ruta explícita separada y se rechazan en ETL genérico. No es validación clínica
ni cobertura completa de elementos. Ver [ADR 0013](docs/adr/0013-all-r4-etl-coverage.md).

La ruta experimental `etl_preview_structural()` usa modelos locales fijados
de fhircore/fhirbuild para Patient/Observation sintéticos R4B/R5. No reutiliza
mapeos R4 ni escribe a un servidor; validación estructural limitada con alcance
explícito, no clínica. Ver [ADR 0014](docs/adr/0014-versioned-structural-preview.md).

La extensión sintética estructural añade DSTU2 1.0.2, STU3 3.0.2 y R6
6.0.0-snapshot1 experimental, sólo Patient/Observation con campos acotados.
DSTU1 no es destino de construcción ETL; no se atribuye cobertura integral.

## Candidato unificado

R4: 143 tipos ordinarios (id/versión y replay); contenedores especiales separados. DSTU2, STU3, R4B, R5 y R6 snapshot: sólo Patient/Observation sintéticos con campos acotados. DSTU1 rechazado. [Matriz de versiones y evidencia](docs/unified-candidate.md).

El prefijo `demo-` identifica una convención de pruebas; no anonimiza, no
detecta datos personales de salud ni constituye una barrera de seguridad.
No usar registros reales hasta contar con autorización institucional,
controles de protección de datos y validaciones independientes de seguridad y clínica.

La versión 0.2.0 de esta rama es sólo [preflight propuesto](docs/cran-preflight-0.2.0.md): el modo estructural release requiere versiones exactas y huella SHA-256 del modelo; no instalación automática de GitHub, ni envío a CRAN.

La entrada NDJSON plana/gzip se verifica en bytes descomprimidos (16 MiB por línea, profundidad 128), UTF-8 estricto sin NUL bruto ni claves JSON duplicadas. CRLF, línea final sin LF y valores repetidos válidos se aceptan. Es control de entrada, no validación clínica o límite de memoria del evaluador. Las huellas anteriores requieren reemplazo explícito si cambia la identidad del contrato.

### CSV y Parquet locales (experimental)

`etl_preview_file()` usa DuckDB 2.0.1 en memoria, con ruta única enlazada, sin SQL arbitrario, URLs, GLOB ni destino remoto. [Prueba sintética](https://github.com/f-slg/fhiretl/actions/runs/51993576967): 2 Patient CSV y 2 Observation Parquet, texto decimal/BIGINT/UTC exacto, límites y replay. No suma nuevos motores DB. [ADR](docs/adr/0017-local-csv-parquet.md).
