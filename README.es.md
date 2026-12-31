# fhiretl <img src="man/figures/logo.png" align="right" height="120" alt="Logotipo hexagonal de fhiretl" />

**Flujos HL7® FHIR® transaccionales y reproducibles en R: extracción acotada, construcción local y analítica.**

[English](README.md) · [Hoja de ruta](ROADMAP.md) · [Seguridad](SECURITY.md) · [Licencia MIT](LICENSE.md) · [Matriz de capacidades de los seis paquetes](https://github.com/f-slg/fhiretl/blob/acf89d0b50701b246f55e9006196b5647bbcca2d/docs/SIX-PACKAGE-CAPABILITY-MATRIX.md)

> **Esta rama de desarrollo usa 0.0.0.9000.** Carga en SQLite una
> copia completa de archivos NDJSON locales. El candidato histórico **0.2.0**
> y los adaptadores experimentales descritos más abajo corresponden a otras
> revisiones. Comprueba el commit antes de depender de una función.

## Probar una carga local

Con DBI, RSQLite y fhirviews instalados, este ejemplo carga tres pacientes
sintéticos en una base en memoria. Repetir la operación conserva las filas
y el punto de control.

```r
library(fhiretl)
local({
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  on.exit(DBI::dbDisconnect(con))
  f <- system.file("extdata", "patients.ndjson", package = "fhiretl", mustWork = TRUE)
  v <- system.file("extdata", "patients-view.json", package = "fhiretl", mustWork = TRUE)
  first <- etl_run(f, v, con, "patients")
  again <- etl_run(f, v, con, "patients")
  checkpoint <- etl_checkpoint(con, "patients")
  stopifnot(first$status == "committed", again$status == "unchanged",
            checkpoint$rows == 3L, checkpoint$input_policy == "ndjson-v2",
            identical(first$manifest$run_id, again$manifest$run_id))
})
```

Antes de migrar una carga anterior, revisa los archivos de origen,
las tablas dependientes y los índices. La política de entrada `ndjson-v2`
exige indicar `replace = TRUE` una vez para renovar un punto de control
anterior. Una clave foránea hacia la tabla impide sustituirla. Un cambio
de columnas que invalide una vista SQL revierte la operación. Tras una
sustitución correcta, vuelve a crear los índices y disparadores que necesites.

Para extraer claves de referencia, usa `server` en `etl_run()` con una
versión de fhirviews que admita ese argumento. Procesa cada origen por
separado. Las referencias a otros servidores devuelven claves ausentes y
un aviso. El punto de control guarda una huella del origen indicado y otra
del evaluador JavaScript cuando está disponible. Consulta los límites y
requisitos en `?etl_run`.

## Mapa de evidencia actual (26 de diciembre de 2026)

La [matriz de los seis paquetes](https://github.com/f-slg/fhiretl/blob/acf89d0b50701b246f55e9006196b5647bbcca2d/docs/SIX-PACKAGE-CAPABILITY-MATRIX.md) distingue main, archivos ordinarios preparados y pruebas de desarrollo. La propuesta ordinaria **0.2.0** permanece en `c64693403fb1b0ef24b8477452f0848738b9a37e`, verificada con los cinco paquetes congelados. El candidato de desarrollo de ETL usado por la integración estricta más reciente es `1fc072e74ddd7363a2f4541864dc68d8540ebb32` (0.2.0.9001), **no** el archivo preparado ni main. La [integración de seis paquetes renombrados 52031657764](https://github.com/f-slg/fhirstack/actions/runs/52031657764) comprobó candidatos exactos y dos pistas independientes de fhircdm.

- **R4 amplio:** [CI estricto 52026692069](https://github.com/f-slg/fhirstack/actions/runs/52026692069) ejecutó 147 ejemplos/recursos sintéticos de los 143 tipos R4 ordinarios, con 143 tablas SQLite gestionadas separadas, identidad, hashes de origen/contenido tipado y repetición sin cambios. Rechazó claves duplicadas y UTF-8 inválido en reemplazo preservando tabla/checkpoint anteriores. Bundle, Binary y Parameters son tres tipos concretos especiales, con rutas explícitas distintas; Resource/DomainResource son abstractos. No es validación de cada campo/perfil clínico ni de un grafo colectivamente cerrado. [Informe exacto](https://github.com/f-slg/fhirstack/blob/6f762fa297a314dd4c7980f1db2128401cf86b5e/benchmarks/R4-STRICT-ETL-OBSERVED.md).
- **Versiones exactas:** cabeza real PR49 de fhirviews `672ada20e29a878cd34ea05a5efcc4d6674c1f09` y descendiente estricto `8c5f4805699398f66080965fe4de7cf87510d8de` son 0.6.0.9000 (0.7.0 planificada, no publicada). Ambos tienen evidencia de construcción acotada de los 143; solo el segundo exporta el lector estricto exigido por la integración revisada. [Comparación de dos pistas](https://github.com/f-slg/fhirstack/actions/runs/52025738599).
- **Fuentes:** ocho configuraciones probadas de previsualización de base de datos, no 32 motores. El candidato anterior `b07a3085ea22d09f749ba41f4b1524056eaba839` reconfirmó PostgreSQL/MySQL/Mongo [52002562398](https://github.com/f-slg/fhiretl/actions/runs/52002562398), MariaDB/ClickHouse/H2 [52003372264](https://github.com/f-slg/fhiretl/actions/runs/52003372264), SQLite/DuckDB [51998971375](https://github.com/f-slg/fhiretl/actions/runs/51998971375), en ámbitos específicos. Registro posterior: ocho rutas DB, dos formatos de archivo, una ruta analítica NDJSON, 21 planificadas. Oracle/SQL Server no verificados. Firebird permanece experimental fuera del registro probado.
- **Ciclo de vida acotado:** [52011104569](https://github.com/f-slg/fhiretl/actions/runs/52011104569), desarrollo `578397be5cc9244f49a06e347573ab5b06a74740`, 40 eventos sintéticos/20 identidades, repetición, 11 cuarentenas, rollback y pérdida simulada de acuse (resultado desconocido, sin reintento automático). No es CDC persistente, almacén clínico durable ni recuperación ante fallos; `etl_run` ordinario sigue siendo snapshot completo con transacción atómica por tabla, no entre tablas ni distribuida.
- **Antes de producción:** validadores independientes, evaluación de perfiles/terminologías, despliegue autorizado, licencias/marcas, privacidad y resiliencia requieren revisión adicional. Sin nuevos envíos a CRAN ni certificación clínica.

## Arquitectura de la familia

| Paquete | Función |
|---|---|
| [fhircore](https://github.com/f-slg/fhircore) | Metadatos exactos de modelos, identidad, referencias y registro de pérdidas |
| [fhirbuild](https://github.com/f-slg/fhirbuild) | Construcción explícita de recursos y grafos locales |
| [fhirviews](https://github.com/f-slg/fhirviews) | FHIRPath, vistas SQL on FHIR y cliente FHIR |
| **fhiretl** | Lecturas acotadas, previsualización, análisis transaccional, procedencia y reconciliación |
| [fhirstack](https://github.com/f-slg/fhirstack) | Verificación explícita de versiones e integración sintética |
| [fhircdm](https://github.com/f-slg/fhircdm) | Vistas previas experimentales FHIR→CDM independientes (OMOP; subconjunto PCORnet separado), fuera de los cinco archivos congelados |

```mermaid
flowchart LR
  A["Fuentes DBI / documentos"] --> B["Lectura y proyección explícitas"]
  B --> C["fhirbuild: grafo local"]
  M["fhircore: modelo fijado"] --> C
  C --> D["Vista previa + manifiesto"]
  E["NDJSON R4 local / gzip"] --> F["fhirviews: ViewDefinition tipada"]
  F --> G["SQLite: staging + huella"]
  G --> H["Publicación atómica"]
  H --> I["Tabla + checkpoint"]
```

## Instalación de la propuesta estable exacta

R >= 4.1.0. Utilice una biblioteca separada y las fuentes ordinarias de los cinco paquetes, sin metadatos de instalación candidata Git SHA. Consulte el [manifiesto final](https://github.com/f-slg/fhircore/blob/qa/final-five-source-freeze-no-submission/docs/FINAL-FIVE-SOURCE-FREEZE.md) y el [archivo temporal de Actions](https://github.com/f-slg/fhircore/actions/runs/52006642444/artifacts/17935057207), que contiene únicamente cinco tarballs públicos y sus huellas SHA-256 (vence el 9 de enero de 2027 a las 16:03 hora Ecuador; requiere acceso autenticado a GitHub). No es una publicación.

| Paquete | Versión propuesta | Fuente exacta |
|---|---|---|
| fhirviews | 0.6.0 | [364106e](https://github.com/f-slg/fhirviews/tree/364106e780db7719f5d8e84be09b21ceddd60be9) |
| fhircore | 0.1.0 | [af19c2e](https://github.com/f-slg/fhircore/tree/af19c2e66c9910ada47d05b273dc464cea5b518f) |
| fhirbuild | 0.2.0 | [5daf912](https://github.com/f-slg/fhirbuild/tree/5daf912fe55df48e7f20b7c8cda103540d83495c) |
| fhiretl | 0.2.0 | [c646934](https://github.com/f-slg/fhiretl/tree/c64693403fb1b0ef24b8477452f0848738b9a37e) |
| fhirstack | 0.1.0 | [ff680e2](https://github.com/f-slg/fhirstack/tree/ff680e2f21cb4a786686018bcb8afc6644953da2) |

Descomprima y compruebe las huellas según el manifiesto antes de instalar. En R:

```r
install.packages(c("cli", "httr2", "jsonlite", "rlang", "V8",
                   "digest", "DBI", "RSQLite"))
archivos <- c("fhirviews_0.6.0.tar.gz", "fhircore_0.1.0.tar.gz",
              "fhirbuild_0.2.0.tar.gz", "fhiretl_0.2.0.tar.gz",
              "fhirstack_0.1.0.tar.gz")
for (f in archivos) install.packages(f, repos = NULL, type = "source")
fhirstack::stack_release_check(strict = TRUE, capabilities = TRUE,
                              fhirviews_version = "0.6.0")
```

Si el archivo ha vencido, clone los repositorios y reconstruya cada fuente mediante `R CMD build` y `R CMD INSTALL` en el orden anterior, usando los SHA completos de la tabla. Para las viñetas de fhirviews se necesitan también knitr, rmarkdown y Pandoc. Una recompilación puede generar hashes distintos. Las instalaciones no descargan automáticamente drivers, JAR, modelos ni credenciales.

La compatibilidad ordinaria publicada de referencia continúa siendo fhirviews **0.5.1**; la correctiva propuesta **0.6.0** se selecciona explícitamente. El modo predeterminado de fhirstack no se cambia silenciosamente. Se verificaron ambos conjuntos exactos en fhiretl; los metadatos de versión no son una atestación criptográfica del contenido instalado.

## Ejemplo: dos Patient ficticios y analítica local R4

```r
library(fhiretl)
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
archivo <- tempfile(fileext = ".ndjson")
m <- fhirbuild::build_mapping("Patient", fields = c(id = "patient_id"))
origen <- fhirbuild::build_source(
  data.frame(patient_id = c("release-demo-p1", "release-demo-p2")), m)
grafo <- fhirbuild::build_graph(list(patients = origen))
fhirbuild::build_write(grafo, archivo)

vista <- system.file("extdata", "patient-id-view.json", package = "fhirstack",
                     mustWork = TRUE)
etl_run(archivo, vista, con, "patients", batch_size = 1L)$status # committed
DBI::dbReadTable(con, "patients") # dos filas
etl_checkpoint(con, "patients")
etl_run(archivo, vista, con, "patients", batch_size = 1L)$status # unchanged
DBI::dbDisconnect(con)
unlink(archivo)
```

Este flujo sintético está comprobado en la [cadena ordinaria final](https://github.com/f-slg/fhircore/actions/runs/52006642444). Se confirma la tabla y su checkpoint en una sola transacción. Una repetición idéntica no duplica filas. No se escribe en un servidor FHIR.

### API propuesta estable

- `etl_run()` y `etl_checkpoint()`: instantáneas completas NDJSON/gzip R4 → SQLite y procedencia.
- `etl_source_registry()` y `etl_source_plan()`: planificación estática por evidencia, sin conexión ni consulta.
- `etl_stream_dbi()`, `etl_preview_fhir()` y `etl_preview_mongo()`: lectura revisada acotada y grafo local R4. Por defecto, simulación sin consulta de los datos.
- `etl_preview_structural()`: subconjunto sintético explícito Patient/Observation con modelo exacto local (DSTU2, STU3, R4B, R5 y R6 snapshot experimental); no convierte versiones semánticamente ni valida perfiles. R4 usa una vía distinta. Consulte el [ejemplo R5 completo en inglés](README.md#version-specific-structural-preview).
- `etl_transaction_preview()`: revisión de transacción sintética; ejecución restringida a una prueba de loopback, no a destinos reales.

Los dos carriles ordinarios (0.5.1 y 0.6.0) fueron comprobados mediante dos Patient R5, modelo fijado, repetición idéntica, rechazo de versiones/SHA/modelo incorrectos y casos separados R4. [CI del ETL](https://github.com/f-slg/fhiretl/actions/runs/52005368896): Linux, 0 errores, 0 advertencias, 1 nota de reloj sin red en `R CMD check --as-cran --no-manual`. No es aceptación de CRAN.

## Ocho configuraciones de fuentes de base de datos probadas

Las pruebas son de configuraciones y fixtures concretos, no garantía genérica de un motor ni de todas las características del driver. SQLite es el único destino analítico probado; las demás son fuentes para previsualización local. Las seis pruebas heterogéneas más recientes se hicieron en candidatos de desarrollo concretos fhirviews 8c5f480, fhirbuild 5d9c4b y fhircore af19c2e; no se repitieron todas con los tarballs finales.

| Fuente | Configuración / alcance real | Evidencia |
|---|---|---|
| SQLite | RSQLite, fuente local, transacción analítica y repetición | [Cadena final](https://github.com/f-slg/fhircore/actions/runs/52006642444) |
| PostgreSQL | 16.8 + RPostgres 1.5.0, filtro enlazado, BIGINT/DECIMAL texto, UTC, nulos y repetición | [CI](https://github.com/f-slg/fhiretl/actions/runs/52002562398) |
| MySQL Community | 8.4.5 + RMariaDB 1.4.0, BIGINT sin signo/DECIMAL texto, UTC, rechazos | [CI](https://github.com/f-slg/fhiretl/actions/runs/52002562398) |
| MongoDB | 7.0.16 + mongolite 4.1.0, ObjectId/Decimal128 y fecha UTC; rechazo de Double/nulos/faltantes | [CI](https://github.com/f-slg/fhiretl/actions/runs/52002562398) |
| MariaDB | 11.4.5 + RMariaDB 1.4.0, BIGINT/DECIMAL texto, UTC y repetición | [CI](https://github.com/f-slg/fhiretl/actions/runs/52003372264) |
| ClickHouse | 26.8.76.5, ODBC oficial 1.7.0/R odbc 1.7.2; SELECT estático revisado, UInt64/Decimal128; enlace de parámetros no verificado | [CI](https://github.com/f-slg/fhiretl/actions/runs/52003372264) |
| H2 | 2.5.252 embebido en memoria, estrategia explícita h2-rjdbc, RJDBC 0.2-10/rJava 1.0-18/DBI 1.4.0/Java 21.0.9+10 | [CI](https://github.com/f-slg/fhiretl/actions/runs/52003372264) |
| DuckDB | R 2.0.1, consulta local con proyecciones explícitas de precisión | [CI](https://github.com/f-slg/fhiretl/actions/runs/51968403633) |

`etl_source_registry()` de la propuesta estable registra 32 rutas: 8 DB con evidencia, 1 analítica NDJSON y 23 previstas. Oracle, SQL Server, IBM Db2, SAP HANA, Snowflake, BigQuery, Spark, Databricks, Redshift, Trino, Presto, Redis, Neo4j, Cassandra y otros motores planificados **no están verificados**. No inferir compatibilidad general ODBC/JDBC. El registro no conecta ni obtiene credenciales y no constituye autorización.

### Experimentos posteriores, fuera de la versión estable congelada

- **CSV y Parquet:** [candidato de desarrollo](https://github.com/f-slg/fhiretl/tree/b07a3085ea22d09f749ba41f4b1524056eaba839); dos recursos sintéticos R4 por formato, texto exacto, repetición y [18 rechazos](https://github.com/f-slg/fhiretl/actions/runs/51994783039) de URL/glob, tamaño/filas/payload, proyecciones, duplicados, bytes NUL/UTF-8, nulos, fechas no admitidas, tipos flotantes/anidados. No es un conector genérico de archivos ni almacenes en la nube.
- **Firebird:** [PR #23](https://github.com/f-slg/fhiretl/pull/23), implementación exacta e6887ae y [evidencia](https://github.com/f-slg/fhiretl/blob/docs/firebird-fixture-evidence/docs/FIREBIRD-FIXTURE-ADAPTER-OBSERVED.md). Exclusivamente fixture local Firebird 5.0.4/Jaybird 6.0.7, estrategia restringida, SHA del JAR realmente cargado, SELECT fijo, un parámetro textual y máximo dos filas, usuario sintético de lectura. Dos Observation con BIGINT/DECIMAL/DATE/NULL de origen, vista local y repetición, ocho rechazos, INSERT denegado y recuperación. [CI dedicado](https://github.com/f-slg/fhiretl/actions/runs/52004716720). **No es un conector Firebird general, no promocionado en el registro ni incluido en la congelación estable.**

- **Firebird por ODBC nativo:** [QA 52026639177](https://github.com/f-slg/fhiretl/actions/runs/52026639177), Firebird 5.0.4 oficial, ODBC **3.5.0-rc3 prerelease**, R odbc 1.7.2. Dos consultas locales revisadas con binding DBI, entero/decimal/fecha/NULL, dos Observation, rechazos por filas/bytes/identidad nula e INSERT denegado y recuperación. [Hashes exactos del driver y fixture](https://github.com/f-slg/fhiretl/blob/3e1316654bb8ca8f502c6de1382ee0b30e56470b/docs/firebird-odbc-qa.md). QA, no conector estable general ni soporte ODBC universal ni promoción.
- **Telemetría de dispositivos:** [52030674285](https://github.com/f-slg/fhiretl/actions/runs/52030674285) b07a, tres lecturas sintéticas ordenadas con decimal/UTC; 1 Device, 1 DeviceMetric, 3 Observation con referencias locales, tres proyecciones/repetición, cuatro rechazos y aislamiento de parámetro. [Informe](https://github.com/f-slg/fhiretl/blob/f9e33798b03b98832c0c6d211964846322b6a9b3/docs/device-telemetry-qa.md). Inspirado en Caliper; únicamente base R4, no wearable real, interpretación clínica ni conformidad Caliper/PoCD.
- **Entrega local Bulk Data:** QA independiente de fhirstack [52030612780](https://github.com/f-slg/fhirstack/actions/runs/52030612780), ETL1fc estricto: tres archivos preexistentes de 324 bytes, 1 Location/2 Device, dos proyecciones SQLite con repetición y reemplazo inválido conservando estado, 22 rechazos. [Informe](https://github.com/f-slg/fhirstack/blob/4acda703adadff8fef6534f274e8b2017617324e/benchmarks/BULK-PUBLIC-HEALTH-LOCAL-OBSERVED.md). URLs inertes, sin inicio/consulta/descarga/auth real, no cliente Bulk exportado de fhiretl ni certificación del acelerador Helios.
- **Protocolo independiente de vigilancia:** [52031947400](https://github.com/f-slg/fhirstack/actions/runs/52031947400), ocho recursos ficticios, cinco proyecciones SQLite locales, repetición y rollback, alcance exacto. [Protocolo reproducible](https://github.com/f-slg/fhirstack/blob/676b9d970b3e81cd25ca57e9ac2e3a2acf2c3d3c/docs/EXTERNAL-SURVEILLANCE-REPRODUCTION.md). Sin servidor real, perfil nacional, incidencia ni cobertura de vacunación real. Pista ordinaria preparada separada.

## Seguridad, precisión y límites

- NDJSON literal de recursos conocidos R4 (143 tipos de fila); rechazo de NUL, claves JSON duplicadas, JSON inválido, tipos desconocidos/abstractos y Bundle/Binary/Parameters, que requieren rutas especiales. No se inventa deduplicación clínica ni upsert incremental.
- Lecturas en conexión propia, autorizada, de solo lectura, SQL revisado y parámetros enlazados cuando el driver está probado. Orden determinista, fuente consistente e inmutable; los límites de campo/documento/lote/total se aplican después de recuperar el lote, no limitan la memoria del driver.
- BIGINT y DECIMAL deben proyectarse explícitamente como texto si se necesita precisión léxica. SQLite REAL es binary64 aproximado. No inferir unidades, fechas faltantes o nulos. Las formas de BSON proyectadas no prueban por sí solas procedencia canónica.
- Publicación local atómica, digest multiconjunto tipado, revisión de esquema/conteo y huella de entrada. Cambiar instantánea gestionada requiere reemplazo explícito. No modificar tablas administradas fuera del paquete.
- Manifiestos y huellas pueden ser sensibles; no son anonimización. No subir datos clínicos, credenciales, extractos/bases reales ni terminología clínica licenciada. fhiretl no descarga paquetes de terminología ni redistribuye bibliotecas terminológicas clínicas licenciadas.

Las pruebas con datos ficticios no constituyen validación clínica ni autorización institucional. [Experimento offline HL7 Validator R4](https://github.com/f-slg/fhircore/blob/qa/official-validator-r4-all-146/docs/OFFICIAL-VALIDATOR-R4-ALL-146.md): 146 fixtures, 59 sin errores fatales/error, 87 con errores; advertencias conservadas. [Grafo sintético cerrado](https://github.com/f-slg/fhircore/actions/runs/52003213281): ocho referencias resueltas, cero errores y doce advertencias. Es evidencia limitada de un grafo y contexto concretos, no convalidación de los modelos completos. Para producción se requieren validación independiente de perfiles, terminologías, seguridad, privacidad, interoperabilidad y aceptación institucional.

## Preparación y licencias

[Congelación final de cinco fuentes](https://github.com/f-slg/fhircore/actions/runs/52006642444): las cinco compiladas y auditadas, instalaciones ordinarias y verificación explícita de gate correctivo y casos sintéticos R4/R5. No se repitió toda la matriz de checks/plataformas en este congelamiento. Quedan separados la aceptación formal, el envío a CRAN, los tags/releases, los checks remotos y cualquier autorización de marca/nombre.

Fuentes oficiales: [FHIR R4](https://hl7.org/fhir/R4/) · [Versiones FHIR](https://hl7.org/fhir/directory.html) · [SQL on FHIR](https://sql-on-fhir.org/) · [DBI](https://dbi.r-dbi.org/) · [Licencia y marca FHIR](https://hl7.org/fhir/R4/license.html)

Código MIT; los estándares, drivers y terminologías de terceros mantienen sus licencias. HL7® y FHIR® son marcas registradas de Health Level Seven International; su mención identifica la especificación técnica, no afiliación ni respaldo. No se afirma permiso de marca o aprobación del nombre.

Autor: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522).
