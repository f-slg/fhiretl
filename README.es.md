# fhiretl <img src="man/figures/logo.png" align="right" height="120" alt="Logotipo hexagonal de fhiretl" />

**Carga archivos HL7® FHIR® R4 en tablas SQLite desde R: todo o nada, sin duplicar filas al repetir y con un registro de lo que se cargó.**

[English](README.md) · [Evidencia técnica](docs/EVIDENCIA.md) · [Hoja de ruta](ROADMAP.md) · [Seguridad](SECURITY.md) · [Novedades](NEWS.md) · [Licencia MIT](LICENSE.md)

> **Versión 0.2.0, en preparación. No está en CRAN.** Probada solo con
> datos ficticios. No la uses con datos reales de pacientes ni en producción
> clínica. Este documento describe el código de esta misma revisión, que
> exporta diez funciones. Las dos principales son `etl_run()` y
> `etl_checkpoint()`; las otras ocho son
> [vistas previas experimentales](#funciones-añadidas-en-la-020).

## Índice

- [Qué problema resuelve](#qué-problema-resuelve)
- [Conceptos mínimos](#conceptos-mínimos)
- [Instalación](#instalación)
- [Primeros pasos](#primeros-pasos)
- [Recorrido completo](#recorrido-completo)
- [Puntos de control](#puntos-de-control)
- [Sustituir una tabla con replace = TRUE](#sustituir-una-tabla-con-replace--true)
- [Si una carga falla a mitad](#si-una-carga-falla-a-mitad)
- [Migrar desde cargas anteriores](#migrar-desde-cargas-anteriores)
- [Referencia de funciones](#referencia-de-funciones)
- [Cómo funciona y lugar en la familia](#cómo-funciona-y-lugar-en-la-familia)
- [Formatos de entrada y salida](#formatos-de-entrada-y-salida)
- [Errores frecuentes](#errores-frecuentes)
- [Preguntas frecuentes](#preguntas-frecuentes)
- [Seguridad y privacidad](#seguridad-y-privacidad)
- [Límites conocidos](#límites-conocidos)
- [Estado, versiones y evidencia](#estado-versiones-y-evidencia)
- [Desarrollo y contribuciones](#desarrollo-y-contribuciones)
- [Cómo citar](#cómo-citar)
- [Licencia y marcas](#licencia-y-marcas)

## Qué problema resuelve

Imagina que cada lunes recibes un archivo con los pacientes de un laboratorio.
Quieres tenerlo en una tabla para consultarlo con SQL. Parece fácil, hasta que:

- alguien carga dos veces el mismo archivo y las filas se duplican;
- el archivo llega cortado y la tabla queda a medias;
- una persona corrige una celda a mano y nadie se entera;
- meses después nadie sabe de qué archivo salió la tabla.

`fhiretl` se ocupa de esos cuatro casos:

| Situación | Qué hace `fhiretl` |
|---|---|
| Repites la misma carga | Responde `unchanged` y no toca las filas |
| El archivo tiene una línea inválida | Se detiene y conserva la tabla anterior |
| Alguien cambió la tabla a mano | Lo detecta y se niega a continuar |
| Quieres saber de dónde salió | Guarda huellas del archivo, la vista y el contenido |

**Úsalo cuando** tengas archivos NDJSON completos en tu equipo, quieras una
tabla SQLite por tipo de recurso y te baste con sustituir la tabla entera en
cada actualización.

**No lo uses cuando** necesites añadir solo los cambios, escribir en otra base
que no sea SQLite, leer directamente de un servidor FHIR, validar perfiles
clínicos o trabajar con datos reales de pacientes.

## Conceptos mínimos

| Término | Qué significa aquí |
|---|---|
| **FHIR R4** | Estándar de HL7 para intercambiar datos de salud. R4 es la versión 4.0.1. |
| **Recurso** | Una ficha FHIR en JSON: un `Patient`, una `Observation`, etc. |
| **NDJSON** | Archivo de texto con un recurso JSON por línea. |
| **Referencia** | Enlace de un recurso a otro, como `"Patient/p1"`. |
| **ViewDefinition** | Receta en JSON que dice qué columnas sacar de cada recurso. Viene de la especificación [SQL on FHIR](https://sql-on-fhir.org/). |
| **FHIRPath** | Lenguaje de las rutas de esa receta, por ejemplo `birthDate`. |
| **ETL** | Extraer, transformar y cargar datos. |
| **Transacción** | Grupo de cambios que se guarda entero o no se guarda. |
| **Tabla gestionada** | Tabla creada por `etl_run()`, con su punto de control. |
| **Punto de control** | Ficha de la última carga confirmada de una tabla. |
| **SHA-256** | Huella de un contenido. Si cambia un byte, cambia la huella. |
| **Clave foránea** | Regla de SQL por la que una tabla depende de las filas de otra. |

## Instalación

Necesitas **R 4.1.0 o posterior**. El paquete no contiene código compilado,
pero sí lo tienen algunas de sus dependencias.

| Paquete | Para qué |
|---|---|
| `DBI`, `RSQLite` | Conexión y base SQLite. `RSQLite` es una dependencia sugerida, pero `etl_run()` la necesita. |
| `digest` | Huellas SHA-256 |
| `jsonlite` | Lectura de JSON |
| `fhirviews` (0.5.1 o posterior) | Evalúa la ViewDefinition |
| `fhirbuild`, `fhircore`, `mongolite`, `httr2` | Opcionales: solo para algunas [funciones añadidas en la 0.2.0](#funciones-añadidas-en-la-020) |

`fhirviews` usa `V8` y `httr2`. En Windows y macOS, CRAN suele ofrecer esas
dependencias ya compiladas. En Linux pueden hacer falta bibliotecas del
sistema; en Debian y Ubuntu suelen ser `libnode-dev`, `libcurl4-openssl-dev` y
`libssl-dev`. Si falta alguna, el mensaje de instalación indica cuál.

La revisión de `fhirviews` es la futura 0.7.0. Tiene `server` e incluye la
corrección del [fallo que devolvía los datos originales](https://github.com/f-slg/fhirviews/pull/54)
de recursos modificados:

<!-- no-run -->
```r
install.packages(c("remotes", "DBI", "RSQLite", "digest", "jsonlite"))

remotes::install_github("f-slg/fhirviews",
                        ref = "3a61359b9fabc496bf7598023e542409aec85cf7")
remotes::install_github("f-slg/fhiretl", upgrade = "never")

# Opcional, para las vistas previas:
remotes::install_github(c("f-slg/fhircore", "f-slg/fhirbuild"), upgrade = "never")
```

Dos avisos sobre versiones:

- Varios commits comparten el número 0.2.0 hasta que se publique. Para repetir un
  trabajo, instala siempre con `ref = "<sha-del-commit>"`.
- También funciona con `fhirviews` 0.5.1, de CRAN, y con la 0.6.0, pero sin el argumento
  `server` y sin aviso cuando las referencias mezclan varios servidores.

Comprueba que quedó bien:

```r
library(fhiretl)
"server" %in% names(formals(etl_run))
#> [1] TRUE
"servidor" %in% names(formals(fhirviews::vista_ejecutar_lotes))
#> [1] TRUE
```

El primer `TRUE` confirma que tu `fhiretl` tiene `server`. El segundo indica que tu `fhirviews` admite `server`. Si el segundo
es `FALSE`, puedes usar el paquete sin ese argumento.

## Primeros pasos

El paquete trae tres pacientes ficticios y una vista. Este ejemplo los carga
en una base en memoria, que desaparece al cerrar la conexión.

```r
library(fhiretl)

archivo <- system.file("extdata", "patients.ndjson", package = "fhiretl")
vista   <- system.file("extdata", "patients-view.json", package = "fhiretl")
con     <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")

primera <- etl_run(archivo, vista, con, "patients")
primera$status
#> [1] "committed"

DBI::dbReadTable(con, "patients")
#>              id active gender birth_date
#> 1 synthetic-001      1 female       1981
#> 2 synthetic-002      0   male    1990-07
#> 3 synthetic-003      1   <NA>       <NA>
```

Fíjate en tres detalles. `active` pasó a `1` y `0`, porque SQLite guarda así
los valores lógicos. Las fechas incompletas (`1981`, `1990-07`) siguen como
texto, sin inventar el día. Lo que falta en el recurso queda como `NA`.

Repite la carga. Nada cambia:

```r
segunda <- etl_run(archivo, vista, con, "patients")
segunda$status
#> [1] "unchanged"
nrow(DBI::dbReadTable(con, "patients"))
#> [1] 3
DBI::dbDisconnect(con)
```

## Recorrido completo

Un laboratorio ficticio entrega dos archivos: pacientes y resultados de
glucosa. Vas a cargarlos en una base en disco, unirlos con SQL y recibir una
segunda entrega. Los bloques de aquí en adelante se ejecutan en orden, en la
misma sesión de R.

### 1. Prepara los archivos

En la práctica ya los tendrías. Aquí los escribimos en una carpeta temporal.

```r
carpeta <- file.path(tempdir(), "demo-fhiretl")
dir.create(carpeta)

f_pacientes <- file.path(carpeta, "pacientes.ndjson")
writeLines(c(
  '{"resourceType":"Patient","id":"p1","gender":"female","birthDate":"1984-03-02"}',
  '{"resourceType":"Patient","id":"p2","gender":"male","birthDate":"1990-07"}'
), f_pacientes)

f_glucosa <- file.path(carpeta, "glucosa-semana1.ndjson")
writeLines(c(
  '{"resourceType":"Observation","id":"o1","status":"final","subject":{"reference":"Patient/p1"},"effectiveDateTime":"2026-01-05","valueQuantity":{"value":92.5,"unit":"mg/dL"}}',
  '{"resourceType":"Observation","id":"o2","status":"final","subject":{"reference":"Patient/p2"},"effectiveDateTime":"2026-01-06","valueQuantity":{"value":131,"unit":"mg/dL"}}'
), f_glucosa)
```

### 2. Describe las columnas que quieres

Una vista puede ser un archivo JSON, un texto JSON o una lista de R. Cada
columna necesita `name`, `path` y `type`. La función `columna()` solo evita
repetir código.

```r
columna <- function(name, path, type) list(name = name, path = path, type = type)

v_pacientes <- list(
  resourceType = "ViewDefinition", status = "active", resource = "Patient",
  select = list(list(column = list(
    columna("id", "getResourceKey()", "id"),
    columna("gender", "gender", "code"),
    columna("birth_date", "birthDate", "date")
  )))
)

v_glucosa <- list(
  resourceType = "ViewDefinition", status = "active", resource = "Observation",
  select = list(list(column = list(
    columna("id", "getResourceKey()", "id"),
    columna("patient_id", "subject.getReferenceKey(Patient)", "id"),
    columna("date", "effective.ofType(dateTime)", "dateTime"),
    columna("value", "value.ofType(Quantity).value", "decimal"),
    columna("unit", "value.ofType(Quantity).unit", "string")
  )))
)
```

`getResourceKey()` da la clave del propio recurso. `getReferenceKey(Patient)`
da la clave del paciente al que apunta. Con esas dos columnas puedes unir las
tablas.

### 3. Carga las dos tablas

```r
base <- file.path(carpeta, "laboratorio.sqlite")
con <- DBI::dbConnect(RSQLite::SQLite(), base)

etl_run(f_pacientes, v_pacientes, con, "patients")$status
#> [1] "committed"
carga1 <- etl_run(f_glucosa, v_glucosa, con, "glucose")
carga1$status
#> [1] "committed"
carga1$manifest$rows
#> [1] 2
```

Cada llamada es una transacción independiente. Si la segunda falla, la primera
ya quedó guardada.

### 4. Consulta con SQL

```r
DBI::dbGetQuery(con, "
  SELECT p.id, p.gender, g.date, g.value, g.unit
  FROM patients p JOIN glucose g ON g.patient_id = p.id
  ORDER BY g.date")
#>   id gender       date value  unit
#> 1 p1 female 2026-01-05  92.5 mg/dL
#> 2 p2   male 2026-01-06 131.0 mg/dL
```

### 5. Llega la segunda entrega

Cada entrega debe ser **completa**. `etl_run()` sustituye la tabla; no añade
filas. Aquí el segundo archivo contiene solo lo nuevo, así que le pasamos los
dos archivos juntos.

```r
f_glucosa2 <- file.path(carpeta, "glucosa-semana2.ndjson")
writeLines(
  '{"resourceType":"Observation","id":"o3","status":"final","subject":{"reference":"Patient/p1"},"effectiveDateTime":"2026-01-12","valueQuantity":{"value":98,"unit":"mg/dL"}}',
  f_glucosa2)

mostrar_error <- function(expr) {
  tryCatch({ expr; invisible(NULL) }, fhiretl_error = function(e) {
    cat("fase:   ", e$phase, "\nmensaje:", conditionMessage(e), "\n")
  })
}

mostrar_error(etl_run(c(f_glucosa, f_glucosa2), v_glucosa, con, "glucose"))
#> fase:    checkpoint
#> mensaje: A different managed snapshot exists; set replace = TRUE to replace it atomically.
```

El paquete no sustituye nada sin permiso. Dáselo:

```r
carga2 <- etl_run(c(f_glucosa, f_glucosa2), v_glucosa, con, "glucose",
                  replace = TRUE)
carga2$status
#> [1] "committed"
DBI::dbGetQuery(con, "SELECT patient_id, date, value FROM glucose ORDER BY date")
#>   patient_id       date value
#> 1         p1 2026-01-05  92.5
#> 2         p2 2026-01-06 131.0
#> 3         p1 2026-01-12  98.0
```

Si hubieras pasado solo `f_glucosa2`, la tabla tendría una única fila.

### 6. Revisa de dónde salió la tabla

```r
ficha <- etl_checkpoint(con, "glucose")
ficha$resources
#> [1] 3
ficha$rows
#> [1] 3
length(ficha$source_sha256)
#> [1] 2
ficha$columns
#> [1] "id"         "patient_id" "date"       "value"      "unit"
```

## Puntos de control

Al terminar una carga, `etl_run()` guarda una ficha en la tabla
`_fhiretl_state` de la misma base. Hay una por tabla gestionada y describe solo
la **última** carga confirmada; no es un historial. Los datos y su ficha se
guardan en la misma transacción.

### Qué ocurre en cada llamada

1. Se calculan las huellas de los archivos y de la vista.
2. Con ellas y con los datos de la tabla siguiente se forma el `run_id`.
3. Si ya hay una ficha, se comprueba que la tabla conserve sus columnas,
   tipos, número de filas y contenido.
4. Si el `run_id` coincide, devuelve `unchanged`. Si difiere, exige
   `replace = TRUE`.

### Qué cambia el `run_id`

| Cambio | ¿Pide `replace = TRUE`? |
|---|---|
| El contenido o el orden de los archivos | Sí |
| Comprimir el mismo archivo (`.ndjson.gz`) | Sí: se calcula la huella de los bytes comprimidos |
| Solo el nombre o la carpeta del archivo | No |
| La vista | Sí |
| `batch_size` | Sí |
| `server` | Sí |
| La zona horaria de la sesión | Sí |
| La versión de `fhiretl`, `fhirviews` o `RSQLite` | Sí |
| El archivo JavaScript de `fhirviews`, aunque la versión sea igual | Sí |

La zona horaria cuenta porque las fechas sin zona se comparan en la de la
sesión. Para tareas programadas en varios equipos, fija `TZ` y `batch_size`.

```r
copia <- file.path(carpeta, "otro-nombre.ndjson")
invisible(file.copy(f_pacientes, copia))
etl_run(copia, v_pacientes, con, "patients")$status
#> [1] "unchanged"

mostrar_error(etl_run(f_pacientes, v_pacientes, con, "patients", batch_size = 500))
#> fase:    checkpoint
#> mensaje: A different managed snapshot exists; set replace = TRUE to replace it atomically.
```

### Cambios hechos a mano

La huella `content_sha256` cubre valores, tipos, duplicados y orden de las
filas. Si alguien edita la tabla, la siguiente llamada se detiene, incluso con
`replace = TRUE`:

```r
ejecutar <- function(sql) invisible(DBI::dbExecute(con, sql))

ejecutar("UPDATE patients SET gender = 'other' WHERE id = 'p2'")
mostrar_error(etl_run(f_pacientes, v_pacientes, con, "patients", replace = TRUE))
#> fase:    checkpoint
#> mensaje: Managed table content was changed after it was loaded; refusing to continue.
```

Es una parada deliberada: quizá ese cambio importe. Decide primero si quieres
conservarlo. Para descartarlo, borra la tabla y su ficha, y carga de nuevo:

```r
invisible(DBI::dbWithTransaction(con, {
  ejecutar("DROP TABLE patients")
  ejecutar("DELETE FROM _fhiretl_state WHERE target = 'patients'")
}))
etl_run(f_pacientes, v_pacientes, con, "patients")$status
#> [1] "committed"
```

> **Cuidado con ese `DROP TABLE`.** Lo ejecutas tú, sin la protección de
> `fhiretl`. Si otra tabla apunta a esta con `ON DELETE CASCADE` y las claves
> foráneas están activas, SQLite borrará también sus filas. Lee antes la
> sección siguiente.

La huella detecta cambios accidentales. No detiene a quien edite también la
ficha. `etl_checkpoint()` solo lee la ficha; no comprueba las filas.

## Sustituir una tabla con replace = TRUE

`replace = TRUE` da permiso para cambiar una carga gestionada por otra. El
proceso es:

1. Los datos nuevos entran en una tabla provisional, `_fhiretl_stage`.
2. Se comparan los recuentos y se vuelve a comprobar que los archivos no
   cambiaron.
3. Se borra la tabla vieja, la provisional toma su nombre y se renueva la
   ficha.
4. Se confirma todo a la vez.

Hasta el paso 4, cualquier fallo deja la tabla anterior como estaba.

`replace = TRUE` **no** autoriza a:

- sobrescribir una tabla que `fhiretl` no creó;
- sustituir una tabla editada a mano o con el esquema cambiado;
- sustituir una tabla de la que dependen claves foráneas;
- dejar inservible una vista SQL que funcionaba.

### Por qué se rechaza una tabla con claves foráneas dependientes

Sustituir implica borrar la tabla vieja. En SQLite, con las claves foráneas
activas, `DROP TABLE` borra antes todas sus filas. Si otra tabla depende de
ella con `ON DELETE CASCADE`, sus filas **también se borran**. Este ejemplo usa
solo SQLite, sin `fhiretl`, para mostrar el peligro:

```r
prueba <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
sql <- function(...) invisible(DBI::dbExecute(prueba, paste0(...)))
sql("PRAGMA foreign_keys = ON")
sql("CREATE TABLE patients (id TEXT PRIMARY KEY)")
sql("CREATE TABLE samples (code TEXT, patient_id TEXT ",
    "REFERENCES patients(id) ON DELETE CASCADE)")
sql("INSERT INTO patients VALUES ('p1'), ('p2')")
sql("INSERT INTO samples VALUES ('m1', 'p1'), ('m2', 'p2')")

nrow(DBI::dbReadTable(prueba, "samples"))
#> [1] 2
sql("DROP TABLE patients")
nrow(DBI::dbReadTable(prueba, "samples"))
#> [1] 0
DBI::dbDisconnect(prueba)
```

Las dos muestras desaparecieron sin ningún error. Volver a crear `patients` no
las recupera. Con las claves foráneas inactivas no hay cascada, pero podrían
quedar muestras apuntando a pacientes que ya no existen. Por eso `fhiretl`
rechaza la sustitución en ambos casos:

```r
ejecutar("PRAGMA foreign_keys = ON")
ejecutar("CREATE UNIQUE INDEX patients_id ON patients(id)")
ejecutar("CREATE TABLE samples (code TEXT PRIMARY KEY, patient_id TEXT
          REFERENCES patients(id) ON DELETE CASCADE)")
ejecutar("INSERT INTO samples VALUES ('m1', 'p1'), ('m2', 'p2')")

f_pacientes2 <- file.path(carpeta, "pacientes2.ndjson")
writeLines(c(readLines(f_pacientes),
  '{"resourceType":"Patient","id":"p3","gender":"female","birthDate":"2001"}'),
  f_pacientes2)

mostrar_error(etl_run(f_pacientes2, v_pacientes, con, "patients", replace = TRUE))
#> fase:    checkpoint
#> mensaje: Cannot replace a table referenced by a foreign key.
nrow(DBI::dbReadTable(con, "samples"))
#> [1] 2
```

Repetir la carga idéntica sigue permitido, porque no borra nada.

**La salida:** no pongas claves foráneas hacia una tabla gestionada. Guarda la
clave como un dato normal y comprueba los enlaces con una consulta. Si ya
tienes la clave foránea, reconstruye la tabla dependiente sin ella. Haz antes
una copia de la base y adapta las columnas, claves e índices a tu caso:

```r
invisible(DBI::dbWithTransaction(con, {
  ejecutar("CREATE TABLE samples_new (code TEXT PRIMARY KEY, patient_id TEXT)")
  ejecutar("INSERT INTO samples_new SELECT code, patient_id FROM samples")
  ejecutar("DROP TABLE samples")
  ejecutar("ALTER TABLE samples_new RENAME TO samples")
}))
```

### Índices, disparadores y vistas

Al sustituir la tabla se pierden sus **índices y disparadores**. Guarda antes
sus instrucciones y ejecútalas después:

```r
objetos <- DBI::dbGetQuery(con, "
  SELECT sql FROM sqlite_master
  WHERE tbl_name = 'patients' AND type IN ('index', 'trigger')
    AND sql IS NOT NULL")$sql
objetos
#> [1] "CREATE UNIQUE INDEX patients_id ON patients(id)"

etl_run(f_pacientes2, v_pacientes, con, "patients", replace = TRUE)$status
#> [1] "committed"
for (instruccion in objetos) ejecutar(instruccion)
```

Ahora comprueba que cada muestra conserve su paciente. Buscas un cero:

```r
DBI::dbGetQuery(con, "
  SELECT count(*) AS sin_paciente
  FROM samples s LEFT JOIN patients p ON p.id = s.patient_id
  WHERE p.id IS NULL")
#>   sin_paciente
#> 1            0
nrow(DBI::dbReadTable(con, "samples"))
#> [1] 2
```

Las **vistas SQL** se conservan. Si la carga nueva cambia los nombres de las
columnas y una vista que funcionaba deja de compilar, toda la carga se
revierte. Solo se comprueba que compile, no que siga significando lo mismo.

## Si una carga falla a mitad

No tienes que limpiar nada. La tabla anterior y su ficha siguen ahí, y la
tabla provisional desaparece con la transacción.

```r
f_roto <- file.path(carpeta, "pacientes-roto.ndjson")
writeLines(c('{"resourceType":"Patient","id":"p9"}',
             '{"resourceType":"Patient","id":"p10"'), f_roto)

error <- tryCatch(
  etl_run(f_roto, v_pacientes, con, "patients", replace = TRUE),
  fhiretl_error = identity)
conditionMessage(error)
#> [1] "Each nonblank line must be a JSON FHIR resource object (not a Bundle)."
c(fase = error$phase, archivo = error$file_index, linea = error$line)
#>    fase archivo   linea
#> "input"     "1"     "2"

nrow(DBI::dbReadTable(con, "patients"))
#> [1] 3
"_fhiretl_stage" %in% DBI::dbListTables(con)
#> [1] FALSE
```

Qué hacer, en orden:

1. **Lee `phase`, `file_index` y `line`.** Te dicen en qué fase, archivo y
   línea se detuvo. El mensaje nunca copia datos del paciente.
2. **Corrige la causa** en el origen o vuelve a descargar el archivo.
3. **Repite la misma llamada.** No hay carga parcial que continuar: siempre
   empieza desde el principio.
4. **Si el proceso de R se cerró** o se apagó el equipo, abre de nuevo la base
   y repite. SQLite deshace la transacción pendiente al abrirla. No borres ni
   muevas por separado los archivos `-journal` o `-wal` que haya junto a la
   base: SQLite puede necesitarlos para recuperarla.
5. **Si no sabes si terminó**, consulta `etl_checkpoint()`. Si repites la
   llamada y devuelve `unchanged`, la carga anterior se había confirmado.

Para este documento se terminó a la fuerza (`kill -9`) un proceso que
sustituía una tabla de 3 filas por otra de 60 000. Al reabrir la base estaban
las 3 filas y su ficha, y la repetición devolvió `unchanged`. Es una sola
prueba en Linux; no cubre cortes de corriente ni discos dañados.

Una carga de varias tablas son varias transacciones. Si falla la tercera, las
dos primeras quedan confirmadas. Repite todas: las que no cambiaron
responderán `unchanged`.

## Migrar desde cargas anteriores

La 0.2.0 lee los archivos con reglas nuevas, así que las cargas hechas con una
versión anterior piden `replace = TRUE` **una vez**. Si la tabla ya tiene huella
de contenido, el paquete la comprueba antes de sustituirla. Si no la tiene, sigue
esta sección.

Las bases creadas con revisiones antiguas no guardaban la huella del
contenido. Sin ella no se puede saber si alguien editó la tabla, así que el
paquete se detiene y te pide cargarla de nuevo **una vez**.

Antes de empezar:

1. Localiza los archivos de origen. La tabla se vuelve a crear desde ellos.
   Los cambios hechos a mano **se perderán sin aviso**, porque una ficha
   antigua no permite detectarlos.
2. Haz una copia de la base.
3. Busca claves foráneas hacia la tabla. Si las hay, la migración también se
   rechaza.
4. Guarda las instrucciones de índices y disparadores.

Este ejemplo quita la huella de la ficha para **simular** una base antigua. No
lo hagas con una base que te importe.

```r
ejecutar("UPDATE _fhiretl_state
  SET manifest_json = replace(manifest_json, 'content_sha256', 'old_field')
  WHERE target = 'glucose'")
archivos <- c(f_glucosa, f_glucosa2)
mostrar_error(etl_run(archivos, v_glucosa, con, "glucose"))
#> fase:    checkpoint
#> mensaje: This checkpoint has no content hash, so the table cannot be verified; set replace = TRUE to load it again.
```

Copia la base, comprueba que no haya tablas dependientes y migra. Para ver
sus nombres, cambia `count(*)` por `s.name`:

```r
respaldo <- DBI::dbConnect(RSQLite::SQLite(), file.path(carpeta, "respaldo.sqlite"))
RSQLite::sqliteCopyDatabase(con, respaldo)
DBI::dbDisconnect(respaldo)

DBI::dbGetQuery(con, "
  SELECT count(*) AS tablas_dependientes
  FROM sqlite_master AS s JOIN pragma_foreign_key_list(s.name) AS fk
  WHERE s.type = 'table'
    AND lower(fk.\"table\") IN ('glucose', '_fhiretl_state')")
#>   tablas_dependientes
#> 1                   0

etl_run(archivos, v_glucosa, con, "glucose", replace = TRUE)$status
#> [1] "committed"
etl_run(archivos, v_glucosa, con, "glucose")$status
#> [1] "unchanged"
```

Después repite sin `replace`. El `unchanged` confirma que ya está migrada.
También se probó, fuera de este documento, con una base creada por el código
anterior (`89a2773`): dio el mismo mensaje y la misma solución.

Si ya no tienes los archivos de origen, no uses `replace = TRUE`. Conserva la
tabla vieja y carga los datos nuevos con otro nombre de tabla.

```r
DBI::dbDisconnect(con)
```

## Referencia de funciones

| Función | Qué hace | ¿Escribe? |
|---|---|---|
| [`etl_run()`](#etl_run) | Carga NDJSON en una tabla SQLite | Sí, en la base que le das |
| [`etl_checkpoint()`](#etl_checkpoint) | Lee la ficha de una tabla gestionada | No |

Las otras ocho están en [Funciones añadidas en la 0.2.0](#funciones-añadidas-en-la-020).

### `etl_run()`

<!-- no-run -->
```r
etl_run(files, view, con, table, batch_size = 10000L, replace = FALSE, server = NULL)
```

| Argumento | Qué acepta | Por defecto |
|---|---|---|
| `files` | Una o más rutas locales que terminen en `.ndjson` o `.ndjson.gz`. El orden cuenta. No acepta URL ni carpetas. | Obligatorio |
| `view` | Una ViewDefinition: ruta a un JSON, texto JSON o lista de R. | Obligatorio |
| `con` | Conexión `RSQLite` abierta y sin transacción en curso. | Obligatorio |
| `table` | Nombre de 1 a 63 caracteres: empieza por letra minúscula y sigue con minúsculas, números o `_`. No puede empezar por `sqlite_` ni `fhiretl_`. | Obligatorio |
| `batch_size` | Entero positivo: máximo de líneas por bloque. Más pequeño reduce el tamaño de cada bloque y aumenta su número. | `10000L` |
| `replace` | `TRUE` o `FALSE`. Permite sustituir otra carga gestionada. | `FALSE` |
| `server` | Una URL base HTTP(S), o varias que sean alias del **mismo** servidor. | `NULL` |

**Devuelve** una lista con dos elementos:

- `status`: `"committed"` si guardó datos o `"unchanged"` si no hacía falta.
- `manifest`: la ficha de la carga. Sus campos están en
  [Formatos de salida](#salida-la-ficha-de-carga).

Si algo falla, lanza un error de clase `fhiretl_error` con los campos `phase`,
`block`, `line` y `file_index`. Los que no se conocen quedan en `NULL`.

#### El argumento `server`

Dos servidores distintos pueden tener cada uno un `Patient/p1` que son
personas diferentes. `server` dice de cuál vienen tus archivos. No se envía
ninguna petición a esa dirección.

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
f_dos <- tempfile(fileext = ".ndjson")
writeLines(c(
  '{"resourceType":"Observation","id":"o1","subject":{"reference":"https://a.example.invalid/fhir/Patient/p1"}}',
  '{"resourceType":"Observation","id":"o2","subject":{"reference":"https://b.example.invalid/fhir/Patient/p1"}}'
), f_dos)
v_enlace <- list(
  resourceType = "ViewDefinition", status = "active", resource = "Observation",
  select = list(list(column = list(
    list(name = "id", path = "getResourceKey()", type = "id"),
    list(name = "patient_id", path = "subject.getReferenceKey(Patient)", type = "id")
  )))
)

mostrar_error(etl_run(f_dos, v_enlace, con, "links"))
#> fase:    transform
#> mensaje: References span multiple servers. Set server to the source base URL before joining keys.
x <- etl_run(f_dos, v_enlace, con, "links", server = "https://a.example.invalid/fhir")
#> Warning: References to other servers have no local key.
DBI::dbReadTable(con, "links")
#>   id patient_id
#> 1 o1         p1
#> 2 o2       <NA>
```

La referencia al otro servidor queda como `NA`, con un aviso. Procesa cada
origen por separado. La ficha guarda una huella de la dirección, no la
dirección.

### `etl_checkpoint()`

<!-- no-run -->
```r
etl_checkpoint(con, table)
```

| Argumento | Qué acepta | Por defecto |
|---|---|---|
| `con` | Conexión `RSQLite` abierta | Obligatorio |
| `table` | Nombre de la tabla, con las mismas reglas que en `etl_run()` | Obligatorio |

**Devuelve** la ficha como lista, o `NULL` si la tabla no tiene ninguna. No
crea fichas ni comprueba las filas.

```r
etl_checkpoint(con, "links")$rows
#> [1] 2
is.null(etl_checkpoint(con, "no_existe"))
#> [1] TRUE
DBI::dbDisconnect(con)
```

### Funciones añadidas en la 0.2.0

Estas ocho van en sentido contrario: leen una tabla de una base de datos y
muestran los recursos FHIR que saldrían de ella. **Son vistas previas**: no
guardan nada ni envían nada a un servidor real.

| Función | Qué hace | Necesita |
|---|---|---|
| [`etl_stream_dbi()`](#etl_stream_dbi) | Lee un `SELECT` por bloques | El controlador DBI de tu base |
| [`etl_preview_fhir()`](#etl_preview_fhir) | Construye recursos R4 desde un `SELECT` | `fhirbuild` |
| [`etl_preview_mongo()`](#etl_preview_mongo) | Lo mismo, desde una colección de MongoDB | `fhirbuild`, `mongolite` |
| [`etl_preview_file()`](#etl_preview_file) (en desarrollo) | Lo mismo, desde un archivo local CSV o Parquet | `fhirbuild`, `duckdb` 2.0.1 |
| [`etl_preview_structural()`](#etl_preview_structural) | `Patient` u `Observation` en DSTU2, STU3, R4B, R5 o R6 | `fhirbuild`, `fhircore` y el modelo oficial |
| [`etl_transaction_preview()`](#etl_transaction_preview) | Revisa un `Bundle` de transacción antes de enviarlo | `httr2`, solo con `execute = TRUE` |
| [`etl_source_registry()`](#etl_source_registry-y-etl_source_plan) | Lista 32 orígenes y qué se ha probado de cada uno | — |
| [`etl_source_plan()`](#etl_source_registry-y-etl_source_plan) | Muestra la ficha de un origen | — |

Las que leen datos o envían algo empiezan en modo de prueba: con
`dry_run = TRUE` (o `execute = FALSE`) revisan los argumentos y devuelven un
plan, sin ejecutar la consulta.

Todos los ejemplos de esta sección usan esta tabla ficticia:

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbWriteTable(con, "personas", data.frame(
  codigo = c("p1", "p2", "p3"),
  sexo   = c("female", "male", "female"),
  nacio  = c("1980-01-02", "1990-07-15", "2001-11-30")))
```

#### `etl_stream_dbi()`

Pasa cada bloque de filas a tu función (`callback`). No guarda las filas.

```r
consulta <- "SELECT codigo, sexo FROM personas WHERE nacio >= ? ORDER BY codigo"
plan <- etl_stream_dbi(con, consulta, params = list("1985-01-01"))
plan$status
#> [1] "dry-run"

total <- 0
resultado <- etl_stream_dbi(con, consulta, params = list("1985-01-01"),
  callback = function(filas, bloque) total <<- total + nrow(filas),
  batch_size = 1, dry_run = FALSE)
resultado$status
#> [1] "read"
c(filas = resultado$rows, bloques = resultado$batches, total = total)
#>   filas bloques   total
#>       2       2       2
```

| Argumento | Qué admite | Por defecto |
|---|---|---|
| `con` | Conexión DBI abierta, con una cuenta de solo lectura | Obligatorio |
| `query` | Un `SELECT`, sin punto y coma. Nunca un texto escrito por terceros. | Obligatorio |
| `params` | Lista con el valor de cada marcador | `list()` |
| `callback` | Función que recibe el bloque y su número | `NULL` |
| `batch_size` | Máximo de filas por bloque | `1000L` |
| `max_rows` | Si la consulta da más filas, se detiene con un error | `100000L` |
| `dry_run` | `TRUE` devuelve el plan sin ejecutar la consulta | `TRUE` |
| `strategy` | `"dbi-bind"`, o `"h2-rjdbc"` para la versión exacta de H2 probada | `"dbi-bind"` |

Si falla a mitad, no deshace lo que tu `callback` ya hizo. Comprobar que el
texto empieza por `SELECT` no hace segura una consulta: un `SELECT` puede
llamar a funciones que escriben.

#### `etl_preview_fhir()`

Cada fila da un recurso. La correspondencia se hace con
`fhirbuild::build_mapping()`.

```r
mapa <- fhirbuild::build_mapping("Patient",
  fields = c(id = "codigo", gender = "sexo", birthDate = "nacio"))
consulta <- "SELECT codigo, sexo, nacio FROM personas ORDER BY codigo"

primera <- etl_preview_fhir(con, consulta, mapa, dry_run = FALSE,
                            include_bundle = TRUE)
primera$status
#> [1] "offline-preview"
primera$manifest$resources
#> [1] 3
paquete <- jsonlite::fromJSON(primera$bundle_json, simplifyVector = FALSE)
str(paquete$entry[[1]]$resource)
#> List of 4
#>  $ resourceType: chr "Patient"
#>  $ id          : chr "p1"
#>  $ gender      : chr "female"
#>  $ birthDate   : chr "1980-01-02"
```

Guarda `manifest` y pásalo como `previous` la próxima vez para saber si algo
cambió:

```r
otra <- etl_preview_fhir(con, consulta, mapa, dry_run = FALSE,
                         previous = primera$manifest)
otra$reconciliation
#> [1] "identical"

cambio <- DBI::dbExecute(con, "UPDATE personas SET sexo = 'other' WHERE codigo = 'p2'")
etl_preview_fhir(con, consulta, mapa, dry_run = FALSE,
                 previous = primera$manifest)$reconciliation
#> [1] "collection-changed"
```

| `reconciliation` | Significado |
|---|---|
| `first` | No pasaste `previous` |
| `identical` | Los mismos recursos con el mismo contenido |
| `identities-changed` | Se añadieron o quitaron recursos |
| `collection-changed` | Los mismos recursos con otro contenido |
| `engine-changed` | El mismo contenido con otra versión de `fhirviews` o `fhirbuild` |

Un valor incorrecto detiene toda la vista previa. Por ejemplo, una fecha que no
lo es:

```r
cambio <- DBI::dbExecute(con, "UPDATE personas SET nacio = 'hola' WHERE codigo = 'p3'")
error <- tryCatch(etl_preview_fhir(con, consulta, mapa, dry_run = FALSE),
                  fhiretl_error = identity)
c(fase = error$phase, mensaje = conditionMessage(error))
#>                                       fase
#>                                  "preview"
#>                                    mensaje
#> "Construction or graph validation failed."
```

| Argumento | Qué admite | Por defecto |
|---|---|---|
| `con`, `query`, `params`, `strategy` | Como en `etl_stream_dbi()`. Añade siempre `ORDER BY`. | |
| `mapping` | Resultado de `fhirbuild::build_mapping()` | Obligatorio |
| `batch_size`, `max_rows` | Filas por bloque y en total | `1000L`, `10000L` |
| `dry_run` | `TRUE` devuelve solo el plan | `TRUE` |
| `previous` | `manifest` de una vista previa anterior | `NULL` |
| `include_bundle` | `TRUE` añade el JSON en `bundle_json` | `FALSE` |
| `target_fhir_version` | `"R4"` o `"4.0.1"` | `"R4"` |
| `byte_limits` | Máximo de bytes por campo, fila, bloque y en total | 1, 2, 8 y 64 MiB |
| `expected_engine_shas` | Commits exactos que exiges de `fhirviews` y `fhirbuild` | `NULL` |

Mantiene todos los recursos en memoria para comprobar las referencias entre
ellos. Cuenta con unos 1,4 segundos por cada mil filas.

#### `etl_preview_mongo()`

Funciona como la anterior, pero lee documentos. Declara el tipo de cada campo:
`text`, `oid`, `decimal` o `date`. Un campo ausente, nulo, anidado o con una
lista detiene la lectura. Este ejemplo necesita un servidor MongoDB y no se
ejecutó para este documento:

<!-- no-run -->
```r
personas <- mongolite::mongo("personas", url = "mongodb://127.0.0.1")
etl_preview_mongo(personas,
  columns = c(codigo = "text", sexo = "text", nacio = "text"),
  mapping = mapa, query = "{}", dry_run = FALSE)
```

#### `etl_preview_file()`

En desarrollo (0.2.0.9001); no está en la 0.2.0. Construye recursos R4 desde un
archivo local CSV o Parquet. Necesita `fhirbuild` y exactamente `duckdb` 2.0.1.

```r
archivo <- tempfile(fileext = ".csv")
writeLines(c("code,sex,seen", "demo-p1,female,2026-01-02T00:00:00Z",
             "demo-p2,male,2026-01-03T00:00:00Z"), archivo)
mapa <- fhirbuild::build_mapping("Patient", fields = c(id = "id", gender = "gender"))
columnas <- c(id = "code", gender = "sex")   # salida = columna del archivo

etl_preview_file(archivo, mapa, columnas)$status
#> [1] "dry-run"
primera <- etl_preview_file(archivo, mapa, columnas, dry_run = FALSE)
primera$manifest$resources
#> [1] 2
etl_preview_file(archivo, mapa, columnas, dry_run = FALSE,
                 previous = primera$manifest)$reconciliation
#> [1] "identical"
```

- Usted indica las columnas que se usan. Un valor vacío en una de ellas detiene
  la vista previa.
- Los decimales y los enteros grandes conservan su texto exacto. Indique las
  fechas y horas UTC en `utc_columns`; en Parquet se rechazan las que no tienen
  zona horaria.
- CSV: comas, UTF-8 y una cabecera sencilla sin comillas. Parquet: sin columnas
  anidadas ni de coma flotante, aunque no las use.
- DuckDB solo puede abrir ese archivo: ni otros archivos, ni red, ni extensiones.
- Como máximo 64 MiB (16 por defecto) y 100.000 filas (10.000 por defecto).

#### `etl_preview_structural()`

Construye `Patient` u `Observation`, con pocos campos, en versiones distintas
de R4. Comprueba cada recurso con el modelo oficial, que descargas tú.
`source_scope` debe empezar por `demo-`, como recordatorio de que es solo para
datos inventados; ese nombre no anonimiza nada. Por el mismo motivo, cada `id`
debe empezar por `DEMO-`.

`engine_mode = "release"` exige estas versiones exactas, instaladas desde un
paquete fuente. Si las instalaste con `remotes::install_github()`, las rechaza,
porque esa instalación anota un commit. Tampoco acepta la versión de desarrollo
de `fhirviews`. A cambio, no tienes que escribir los commits de cada paquete.

Este ejemplo necesita el modelo oficial de R5, así que no se ejecuta con el
resto del documento. Se probó aparte:

<!-- no-run -->
```r
carpeta <- "hl7.fhir.r5.core/package"  # modelo oficial de R5, ya descomprimido
DBI::dbWriteTable(con, "prueba", data.frame(codigo = "DEMO-1", sexo = "female"))

etl_preview_structural(con, "SELECT codigo, sexo FROM prueba ORDER BY codigo",
  resource = "Patient", fields = c(id = "codigo", gender = "sexo"),
  target_fhir_version = "5.0.0", model_directory = carpeta,
  source_scope = "demo-readme", engine_mode = "release",
  expected_versions = c(fhirviews = "0.6.0", fhirbuild = "0.2.0",
                        fhircore = "0.1.0"),
  expected_model_manifest =
    "sha256:f5f9b92e2c9556f82891795bf0d18b870019a4e296ea8b3d456efd440f95b2e1",
  dry_run = FALSE, include_resources = TRUE)$resource_json
#> [1] "{\"resourceType\":\"Patient\",\"id\":\"DEMO-1\",\"gender\":\"female\"}"
```

`expected_model_manifest` es la huella del modelo. La de arriba es la de R5
5.0.0. Para ver la de otra versión, usa
`fhirbuild::build_core_model(carpeta, version)$manifest_fingerprint`.

| Versión | `target_fhir_version` | Campos de `Observation` que añade |
|---|---|---|
| DSTU2 | `"1.0.2"` | `comments` |
| STU3 | `"3.0.2"` | `comment`, `valueBoolean` |
| R4B | `"4.3.0"` | `valueBoolean`, `valueInteger` |
| R5 | `"5.0.0"` | Los anteriores, `subject.reference`, `effectiveDateTime` |
| R6 (borrador) | `"6.0.0-snapshot1"` | `valueBoolean`, `valueInteger`, `organizer`, `statusReason.text` |

`Patient` admite siempre `id`, `active`, `gender` y `birthDate`. Todas las
versiones de `Observation` admiten `id`, `status`, `code.text` y `valueString`.

#### `etl_transaction_preview()`

Revisa un `Bundle` de transacción R4 en el que cada entrada es un `PUT` con
`ifMatch`, para no sobrescribir una versión que no has visto.

```r
transaccion <- '{"resourceType":"Bundle","type":"transaction","entry":[{
  "fullUrl":"https://servidor.example/fhir/Patient/p1",
  "resource":{"resourceType":"Patient","id":"p1","gender":"female"},
  "request":{"method":"PUT","url":"Patient/p1","ifMatch":"W/\\"1\\""}}]}'
revision <- etl_transaction_preview(transaccion, "https://servidor.example/fhir")
revision$status
#> [1] "dry-run"
revision$entries
#> [1] 1

error <- tryCatch(
  etl_transaction_preview(transaccion, "https://servidor.example/fhir", execute = TRUE),
  fhiretl_error = identity)
conditionMessage(error)
#> [1] "Execution is restricted to a disposable HTTP loopback test service."
```

Con `execute = TRUE` solo envía a un servidor de prueba en tu propio equipo
(`http://127.0.0.1:puerto/...`). No hay forma de usarla con un servidor real.

#### `etl_source_registry()` y `etl_source_plan()`

Leen una lista incluida en el paquete. No se conectan a nada.

```r
origenes <- etl_source_registry()
table(origenes$status)
#>
#>                 planned     verified_db_preview verified_file_analytics
#>                      21                       8                       1
#>   verified_file_preview
#>                       2
origenes$source[origenes$db_preview_verified]
#> [1] "sqlite"     "postgresql" "mariadb"    "mysql"      "duckdb"
#> [6] "clickhouse" "mongodb"    "h2"

ficha <- etl_source_plan("oracle")
ficha$status
#> [1] "planned"
tryCatch(etl_source_plan("oracle", require_verified = TRUE),
         error = conditionMessage)
#> [1] "Source is planned; no synthetic integration evidence yet."
DBI::dbDisconnect(con)
```

`verified_db_preview` significa que se probó una vez, con datos inventados y una
versión concreta de la base. `planned` significa que no se ha probado nada.

## Cómo funciona y lugar en la familia

```mermaid
flowchart LR
  A["Archivos .ndjson o .ndjson.gz"] --> B["Revisión línea a línea y huellas"]
  V["ViewDefinition"] --> C["fhirviews: recursos a filas"]
  B --> C
  C --> D["Tabla provisional"]
  D --> E{"¿Cuadran recuentos y huellas?"}
  E -- "Sí" --> F["Tabla + punto de control, juntos"]
  E -- "No" --> G["Se deshace todo"]
```

| Paquete | Para qué sirve |
|---|---|
| [fhircore](https://github.com/f-slg/fhircore) | Piezas comunes de versión, identidad y referencias |
| [fhirbuild](https://github.com/f-slg/fhirbuild) | Construir recursos FHIR desde tablas |
| [fhirviews](https://github.com/f-slg/fhirviews) | Convertir recursos FHIR en tablas y consultar servidores |
| **fhiretl** | Cargar esas tablas en SQLite con seguridad y procedencia |
| [fhirstack](https://github.com/f-slg/fhirstack) | Comprobar que las versiones de la familia son compatibles |
| [fhircdm](https://github.com/f-slg/fhircdm) | Vista previa sintética de FHIR a OMOP |
| [fhirsafe](https://github.com/f-slg/fhirsafe) | Seudonimizar recursos y medir el riesgo de reidentificación |

`fhiretl` solo exige `fhirviews`. Las vistas previas usan además `fhirbuild` y,
en un caso, `fhircore`.

## Formatos de entrada y salida

### Entrada: NDJSON

Un recurso por línea, en UTF-8. Es el archivo de ejemplo del paquete:

```json
{"resourceType":"Patient","id":"synthetic-001","active":true,"gender":"female","birthDate":"1981"}
{"resourceType":"Patient","id":"synthetic-002","active":false,"gender":"male","birthDate":"1990-07"}
{"resourceType":"Patient","id":"synthetic-003","active":true}
```

Se aceptan finales de línea LF o CRLF, una marca BOM inicial, líneas en blanco
y una última línea sin salto. Se rechazan:

- líneas que no sean un objeto JSON con `resourceType`;
- tipos que no existen en R4, y también `Bundle`, `Binary` y `Parameters`, que
  no contienen una ficha por línea;
- claves JSON repetidas en un mismo objeto;
- UTF-8 inválido, bytes nulos y secuencias Unicode incompletas;
- líneas de más de 16 MiB ya descomprimidas;
- objetos o listas con más de 128 niveles.

### Entrada: ViewDefinition

```json
{
  "resourceType": "ViewDefinition",
  "name": "synthetic_patients",
  "status": "active",
  "resource": "Patient",
  "select": [
    {"column": [
      {"name": "id", "path": "getResourceKey()", "type": "id"},
      {"name": "active", "path": "active", "type": "boolean"},
      {"name": "gender", "path": "gender", "type": "code"},
      {"name": "birth_date", "path": "birthDate", "type": "date"}
    ]}
  ]
}
```

Cada columna debe declarar un tipo simple. No se admiten columnas con
`collection: true`.

| Tipo FHIR | Tipo en SQLite |
|---|---|
| `boolean`, `integer`, `positiveInt`, `unsignedInt` | `INTEGER` |
| `decimal` | `REAL` |
| `base64Binary`, `canonical`, `code`, `date`, `dateTime`, `id`, `instant`, `markdown`, `oid`, `string`, `time`, `uri`, `url`, `uuid`, `xhtml` | `TEXT` |

Si un paciente tiene varios nombres, usa `forEach` en la vista para obtener
una fila por nombre:

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
f <- tempfile(fileext = ".ndjson")
writeLines('{"resourceType":"Patient","id":"p1","name":[{"family":"Ficticia"},{"family":"Inventada"}]}', f)
v <- list(resourceType = "ViewDefinition", status = "active", resource = "Patient",
  select = list(
    list(column = list(list(name = "id", path = "getResourceKey()", type = "id"))),
    list(forEach = "name",
         column = list(list(name = "family", path = "family", type = "string")))))
x <- etl_run(f, v, con, "names")
DBI::dbReadTable(con, "names")
#>   id    family
#> 1 p1  Ficticia
#> 2 p1 Inventada
DBI::dbDisconnect(con)
```

### Salida: tablas en la base

| Tabla | Contenido |
|---|---|
| La que tú nombras | Los datos, con las columnas de la vista. Sin claves ni índices. |
| `_fhiretl_state` | Las fichas: `target`, `run_id`, `manifest_json`, `format` |
| `_fhiretl_stage` | Provisional. No queda después de una carga. |

### Salida: la ficha de carga

| Campo | Contenido |
|---|---|
| `format` | Versión del formato de ficha: `1` |
| `run_id` | Huella que identifica la carga |
| `table`, `resource` | Tabla de destino y tipo de recurso de la vista |
| `input_policy` | Reglas de lectura: `"ndjson-v3"` |
| `timezone` | Zona horaria de la sesión |
| `server_aware` | Si el `fhirviews` instalado admite `server` |
| `reference_server_sha256` | Huella de las direcciones de `server`, o `NULL` |
| `source_sha256` | Una huella por archivo, en orden |
| `view_sha256` | Huella de la vista |
| `columns`, `fhir_types` | Columnas y sus tipos FHIR |
| `batch_size`, `blocks` | Tamaño y número de bloques |
| `resources`, `rows` | Recursos leídos y filas guardadas |
| `content_sha256` | Huella de las filas guardadas |
| `fhirviews_version`, `fhiretl_version`, `sqlite_adapter_version` | Versiones usadas |
| `evaluator_js_sha256` | Huella del archivo JavaScript de `fhirviews` |
| `fhirviews_git_sha` | Commit de `fhirviews`, si la instalación lo anotó |
| `decimal_storage` | Recordatorio de que `decimal` se guarda como número de 64 bits |
| `committed_at_utc` | Fecha y hora de la carga, en UTC |

`resources` cuenta **todas** las líneas con un recurso, también las de otros
tipos. `rows` cuenta las filas obtenidas. Por eso pueden diferir.

## Errores frecuentes

Los mensajes están en inglés y no incluyen datos del archivo. Todos los de
esta tabla se provocaron de verdad para escribirla.

| Fase | Mensaje literal | Causa | Solución |
|---|---|---|---|
| `input` | `Use an open RSQLite connection.` | Conexión cerrada o de otra base | Abre una con `DBI::dbConnect(RSQLite::SQLite(), ...)` |
| `input` | `Supply existing local .ndjson or .ndjson.gz files.` | Ruta mal escrita, URL u otra extensión | Comprueba `file.exists()` y la extensión |
| `input` | `Use a non-reserved lowercase table identifier (1-63 characters).` | Nombre con mayúsculas, espacios o prefijo reservado | Usa algo como `lab_results` |
| `input` | `batch_size must be a positive integer.` | `0`, decimal o `NA` | Usa un entero, como `5000` |
| `input` | `replace must be TRUE or FALSE.` | `NA` u otro valor | Usa `TRUE` o `FALSE` |
| `input` | `Each nonblank line must be a JSON FHIR resource object (not a Bundle).` | JSON roto o recurso repartido en varias líneas | Mira `line` y `file_index`; escribe un recurso por línea |
| `input` | `Use a known R4 row resource (not a Bundle, Binary, Parameters, abstract or unknown type).` | El tipo no existe en R4 o no contiene una sola ficha | Corrige `resourceType`; separa los recursos del `Bundle` |
| `input` | `Duplicate JSON object member names are not permitted.` | Una clave aparece dos veces en el mismo objeto | Corrige el programa que genera el archivo |
| `input` | `Invalid UTF-8 input.` | Archivo en Latin-1 u otra codificación | Conviértelo a UTF-8 |
| `input` | `Raw NUL bytes are not permitted in NDJSON.` | Archivo dañado o en UTF-16 | Vuelve a exportarlo en UTF-8 |
| `input` | `A temporary SQLite object shadows a managed or reserved name.` | Hay una tabla temporal con el mismo nombre | Bórrala o usa otro nombre |
| `input` | `Supply one or more HTTP(S) base URLs for the same FHIR server.` | `server` sin `http(s)://`, con usuario o con `?` | Usa `https://servidor.example/fhir` |
| `input` | `The installed fhirviews cannot scope references. Install a version with server support.` | `server` con `fhirviews` 0.5.1 o 0.6.0 | Instala la revisión indicada en [Instalación](#instalación) |
| `schema` | `The view must name a known R4 row resource type.` | Falta `resource` en la vista o está mal escrito | Escribe, por ejemplo, `Patient` |
| `schema` | `Declare a supported scalar FHIR primitive type for each named column.` | Falta `type`, el tipo no es simple o hay `collection: true` | Declara un tipo de la [tabla de tipos](#entrada-viewdefinition) |
| `transaction` | `Could not begin a transaction; ensure the connection has no active transaction.` | Llamaste a `dbBegin()` antes | Termina esa transacción y repite |
| `transform` | `Input or strict ViewDefinition evaluation failed; load rolled back.` | Un valor no encaja con su tipo o una ruta da varios valores | Mira `block`; revisa los datos o usa `forEach` |
| `transform` | `References span multiple servers. Set server to the source base URL before joining keys.` | Hay referencias a varios servidores | Separa los orígenes y usa `server` |
| `checkpoint` | `A different managed snapshot exists; set replace = TRUE to replace it atomically.` | Cambió algo de la [lista de identidad](#qué-cambia-el-run_id) | Confirma que el cambio es correcto y usa `replace = TRUE` |
| `checkpoint` | `Destination exists without a fhiretl checkpoint; refusing to overwrite.` | La tabla ya existía y no es de `fhiretl` | Usa otro nombre |
| `checkpoint` | `Managed table content was changed after it was loaded; refusing to continue.` | Alguien editó filas | Consulta [Cambios hechos a mano](#cambios-hechos-a-mano) |
| `checkpoint` | `Managed table is missing or does not match its checkpoint; refusing automatic repair.` | Alguien borró la tabla o cambió sus columnas o filas | Averigua qué pasó. Si la tabla ya no existe, borra su fila de `_fhiretl_state` y carga |
| `checkpoint` | `Cannot replace a table referenced by a foreign key.` | Otra tabla depende de esta | Lee [por qué se rechaza](#por-qué-se-rechaza-una-tabla-con-claves-foráneas-dependientes) |
| `checkpoint` | `This checkpoint has no content hash, so the table cannot be verified; set replace = TRUE to load it again.` | Base creada con una revisión anterior | Consulta [Migrar](#migrar-desde-cargas-anteriores) |
| `staging` | `Reserved staging table already exists; refusing to overwrite.` | Existe una tabla `_fhiretl_stage` ajena a la carga | Averigua quién la creó; bórrala solo si no la necesitas |
| `staging` | `Could not create typed staging table.` | Otro proceso tiene bloqueada la base | Cierra el otro proceso y repite |
| `publish` | `Could not publish data and checkpoint; load rolled back.` | Otra conexión estaba leyendo la base al confirmar | Cierra las consultas abiertas y repite |
| `publish` | `Replacement would invalidate an existing SQL view.` | Una vista usa una columna que desaparece | Cambia o borra la vista y repite |

Un ejemplo para ver qué contiene el error:

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
f <- tempfile(fileext = ".ndjson")
writeLines(c('{"resourceType":"Patient","id":"a"}',
             '{"resourceType":"Patient","id":"b","active":"yes"}'), f)
error <- tryCatch(etl_run(f, vista, con, "patients", batch_size = 1),
                  fhiretl_error = identity)
conditionMessage(error)
#> [1] "Input or strict ViewDefinition evaluation failed; load rolled back."
c(fase = error$phase, bloque = error$block)
#>        fase      bloque
#> "transform"         "2"
DBI::dbDisconnect(con)
```

Los errores de lectura indican la línea. Los de evaluación indican solo el
bloque. Con `batch_size = 1`, el bloque equivale a la línea y te ayuda a
encontrarla, aunque la carga será más lenta.

## Preguntas frecuentes

**¿Puedo añadir filas a una tabla?** No. Pasa todos los archivos juntos y usa
`replace = TRUE`.

**¿Quita pacientes duplicados?** No. Dos líneas iguales dan dos filas. Tampoco
decide si dos fichas son la misma persona.

**¿Qué pasa con las líneas de otro tipo de recurso?** Se cuentan en
`resources`, pero no dan filas. Puedes pasar un archivo mezclado con vistas
distintas y tablas distintas.

**¿Valida FHIR?** No. Comprueba la forma del JSON y los tipos que la vista
necesita, y que `resourceType` exista en R4. No comprueba que una fecha sea real:
`"birthDate":"hola"` se guarda como texto. Las vistas previas sí rechazan esa
fecha.

**¿Conserva los decimales exactos?** No siempre. `REAL` es un número binario de
64 bits. Los ceros finales de `1.10` se pierden.

**¿Funciona con DuckDB o PostgreSQL?** Para guardar, no: solo SQLite. Para leer,
las [vistas previas](#funciones-añadidas-en-la-020) admiten otras bases.

**¿Puedo leer la base mientras se carga?** Con la configuración normal de
SQLite, una lectura abierta en otra conexión puede impedir que la carga se
confirme, y una escritura la bloquea. En ambos casos la carga se revierte. Programa las
cargas cuando no haya otros usos.

**¿Puedo enviar los recursos FHIR a un servidor?** No. Las vistas previas solo
los muestran. `etl_transaction_preview()` envía, y solo a un servidor de prueba
en tu equipo.

**¿Puedo borrar `_fhiretl_state`?** Mejor no. Sin ella, `fhiretl` considera
ajenas tus tablas y se niega a sustituirlas.

## Seguridad y privacidad

- `etl_run()` no se conecta a ninguna red. Lee archivos locales y escribe en la
  base que le das.
- Las vistas previas leen de la conexión que tú abres. Usa una cuenta de solo
  lectura. Ninguna función pide, guarda ni muestra contraseñas.
- Con `include_bundle = TRUE` o `include_resources = TRUE`, el resultado
  contiene los datos de cada persona.
- La base contiene los datos **sin cifrar y sin seudonimizar**. Protégela
  igual que los archivos de origen.
- Las huellas no son anonimato. Quien tenga un archivo candidato puede
  comprobar si es el que cargaste. Trata las fichas como información sensible.
- Los mensajes de error no copian datos, rutas ni texto de la base. Tu propio
  código sí podría hacerlo si imprime tablas.
- No publiques datos reales, credenciales ni bases en GitHub.

El paquete no garantiza anonimato, cumplimiento legal ni validez clínica.
Lee [SECURITY.md](SECURITY.md) para informar de un problema.

## Límites conocidos

- `etl_run()` solo carga archivos locales en SQLite, y solo por sustitución
  completa.
- Cada tabla es una transacción. No hay transacción para varias tablas.
- Solo se guarda la ficha de la última carga.
- No sigue los cambios, versiones o borrados de recursos de un servidor.
- No valida perfiles, terminologías ni que las referencias existan.
- No acepta columnas con listas ni objetos.
- `decimal` pierde precisión fuera de lo que admite un número de 64 bits.
- En cada llamada vuelve a leer la tabla entera para comprobarla. En tablas
  grandes, un `unchanged` no es instantáneo.
- Los archivos no deben cambiar durante la carga. Si cambian, se revierte.
- El límite de 16 MiB es por línea. No limita la memoria total.
- Las vistas previas mantienen todo en memoria, no guardan fichas y no validan
  perfiles clínicos.
- Con `fhirviews` 0.5.1 o 0.6.0, dos servidores con el mismo identificador se
  mezclan sin aviso.

## Estado, versiones y evidencia

| Qué | Estado |
|---|---|
| Esta revisión | 0.2.0, en preparación |
| CRAN | No publicada |
| Datos usados | Solo ficticios |
| Este documento | Ejemplos ejecutados con R 4.5.2 en Linux |
| Windows y macOS | El [flujo de comprobación](.github/workflows/R-CMD-check.yaml) los incluye; consulta su resultado para tu revisión en [Actions](https://github.com/f-slg/fhiretl/actions) |

Esta versión une la propuesta 0.2.0
([`c646934`](https://github.com/f-slg/fhiretl/tree/c64693403fb1b0ef24b8477452f0848738b9a37e))
con las correcciones posteriores. Las pruebas con PostgreSQL, MySQL, MariaDB,
MongoDB, ClickHouse y H2 se hicieron sobre esa propuesta y no se han repetido
aquí. Están en **[docs/EVIDENCIA.md](docs/EVIDENCIA.md)**.

Los cambios están en [NEWS.md](NEWS.md) y los planes en
[ROADMAP.md](ROADMAP.md).

## Desarrollo y contribuciones

Desde una copia del repositorio, con `testthat` y `RSQLite` instalados:

```sh
R CMD build .
R CMD check --no-manual fhiretl_0.2.0.tar.gz
```

Lee [CONTRIBUTING.md](CONTRIBUTING.md) antes de proponer un cambio. Usa solo
datos inventados. Los problemas de FHIRPath o de ViewDefinition corresponden a
[fhirviews](https://github.com/f-slg/fhirviews/issues); los demás, a
[las incidencias de fhiretl](https://github.com/f-slg/fhiretl/issues).

## Cómo citar

Indica siempre la versión y el commit, porque varios commits comparten
número. Los datos están en [CITATION.cff](CITATION.cff):

> Salas Guerrero, Ronald Fabricio. *fhiretl: Transactional FHIR Analytics
> and Offline Construction Pipelines*. Versión 0.2.0. https://github.com/f-slg/fhiretl

## Licencia y marcas

Fuentes oficiales: [FHIR R4](https://hl7.org/fhir/R4/) · [Versiones FHIR](https://hl7.org/fhir/directory.html) · [SQL on FHIR](https://sql-on-fhir.org/) · [DBI](https://dbi.r-dbi.org/) · [Licencia y marca FHIR](https://hl7.org/fhir/R4/license.html)

Código [MIT](LICENSE.md); los estándares, drivers y terminologías de terceros mantienen sus licencias. HL7® y FHIR® son marcas registradas de Health Level Seven International; su mención identifica la especificación técnica, no afiliación ni respaldo. No se afirma permiso de marca o aprobación del nombre.

Autor: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522).
