# fhiretl <img src="man/figures/logo.png" align="right" height="120" alt="fhiretl hexagonal logo" />

**Load HL7® FHIR® R4 files into SQLite tables from R: all or nothing, no duplicate rows when you repeat, and a record of what was loaded.**

[Español](README.es.md) · [Technical evidence](docs/EVIDENCE.md) · [Roadmap](ROADMAP.md) · [Security](SECURITY.md) · [News](NEWS.md) · [MIT license](LICENSE.md)

> **Version 0.2.0, in preparation. Not on CRAN.** Tested only with
> fictitious data. Do not use it with real patient data or in clinical
> production. This document describes the code in this same revision, which
> exports ten functions. The two main ones are `etl_run()` and
> `etl_checkpoint()`; the other eight are
> [experimental previews](#functions-added-in-020).

## Contents

- [What problem it solves](#what-problem-it-solves)
- [Minimum concepts](#minimum-concepts)
- [Installation](#installation)
- [First steps](#first-steps)
- [Full walkthrough](#full-walkthrough)
- [Checkpoints](#checkpoints)
- [Replacing a table with replace = TRUE](#replacing-a-table-with-replace--true)
- [If a load fails halfway](#if-a-load-fails-halfway)
- [Migrating from earlier loads](#migrating-from-earlier-loads)
- [Function reference](#function-reference)
- [How it works and its place in the family](#how-it-works-and-its-place-in-the-family)
- [Input and output formats](#input-and-output-formats)
- [Common errors](#common-errors)
- [Frequently asked questions](#frequently-asked-questions)
- [Security and privacy](#security-and-privacy)
- [Known limits](#known-limits)
- [Status, versions and evidence](#status-versions-and-evidence)
- [Development and contributing](#development-and-contributing)
- [How to cite](#how-to-cite)
- [License and trademarks](#license-and-trademarks)

## What problem it solves

Imagine that every Monday you receive a file with the patients of a
laboratory. You want it in a table so you can query it with SQL. It sounds
easy, until:

- someone loads the same file twice and the rows are duplicated;
- the file arrives cut short and the table is left half done;
- a person edits a cell by hand and nobody notices;
- months later, nobody knows which file the table came from.

`fhiretl` deals with those four cases:

| Situation | What `fhiretl` does |
|---|---|
| You repeat the same load | Answers `unchanged` and leaves the rows alone |
| The file has an invalid line | Stops and keeps the previous table |
| Someone changed the table by hand | Detects it and refuses to continue |
| You want to know where it came from | Stores hashes of the file, the view and the content |

**Use it when** you have complete NDJSON files on your computer, want one
SQLite table per resource type, and are happy to replace the whole table on
each update.

**Do not use it when** you need to add only the changes, write to a database
other than SQLite, read directly from a FHIR server, validate clinical
profiles, or work with real patient data.

## Minimum concepts

| Term | What it means here |
|---|---|
| **FHIR R4** | HL7 standard for exchanging health data. R4 is version 4.0.1. |
| **Resource** | A FHIR record in JSON: a `Patient`, an `Observation`, and so on. |
| **NDJSON** | Text file with one JSON resource per line. |
| **Reference** | Link from one resource to another, such as `"Patient/p1"`. |
| **ViewDefinition** | JSON recipe that says which columns to take from each resource. It comes from the [SQL on FHIR](https://sql-on-fhir.org/) specification. |
| **FHIRPath** | Language used for the paths in that recipe, for example `birthDate`. |
| **ETL** | Extract, transform and load data. |
| **Transaction** | Group of changes that is saved whole or not at all. |
| **Managed table** | Table created by `etl_run()`, with its checkpoint. |
| **Checkpoint** | Record of the last committed load of a table. |
| **SHA-256** | Fingerprint of some content. If one byte changes, so does the fingerprint. |
| **Foreign key** | SQL rule that makes one table depend on the rows of another. |

## Installation

You need **R 4.1.0 or later**. The package has no compiled code, but some of
its dependencies do.

| Package | What for |
|---|---|
| `DBI`, `RSQLite` | Connection and SQLite database. `RSQLite` is a suggested dependency, but `etl_run()` needs it. |
| `digest` | SHA-256 hashes |
| `jsonlite` | Reading JSON |
| `fhirviews` (0.5.1 or later) | Evaluates the ViewDefinition |
| `fhirbuild`, `fhircore`, `mongolite`, `httr2` | Optional: only for some of the [functions added in 0.2.0](#functions-added-in-020) |

`fhirviews` uses `V8` and `httr2`. On Windows and macOS, CRAN usually offers
those dependencies already compiled. Linux may need system libraries; on
Debian and Ubuntu they are usually `libnode-dev`, `libcurl4-openssl-dev` and
`libssl-dev`. If one is missing, the installation message says which.

The revision of `fhirviews` is the future 0.7.0. It has `server` and
includes the fix of the [bug that gave back the original data](https://github.com/f-slg/fhirviews/pull/54)
of changed resources:

<!-- no-run -->
```r
install.packages(c("remotes", "DBI", "RSQLite", "digest", "jsonlite"))

remotes::install_github("f-slg/fhirviews",
                        ref = "3a61359b9fabc496bf7598023e542409aec85cf7")
remotes::install_github("f-slg/fhiretl", upgrade = "never")

# Optional, for the previews:
remotes::install_github(c("f-slg/fhircore", "f-slg/fhirbuild"), upgrade = "never")
```

Two warnings about versions:

- Several commits share the number 0.2.0 until it is published. To repeat a
  job, always install with `ref = "<commit-sha>"`.
- It also works with `fhirviews` 0.5.1, from CRAN, and with 0.6.0, but without the `server`
  argument and with no notice when references mix several servers.

Check that it worked:

```r
library(fhiretl)
"server" %in% names(formals(etl_run))
#> [1] TRUE
"servidor" %in% names(formals(fhirviews::vista_ejecutar_lotes))
#> [1] TRUE
```

The first `TRUE` confirms that your `fhiretl` has `server`. The second says that your `fhirviews` supports `server`. If the second is
`FALSE`, you can use the package without that argument.

## First steps

The package includes three fictitious patients and a view. This example loads
them into an in-memory database, which disappears when you close the
connection.

```r
library(fhiretl)

file <- system.file("extdata", "patients.ndjson", package = "fhiretl")
view <- system.file("extdata", "patients-view.json", package = "fhiretl")
con  <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")

first <- etl_run(file, view, con, "patients")
first$status
#> [1] "committed"

DBI::dbReadTable(con, "patients")
#>              id active gender birth_date
#> 1 synthetic-001      1 female       1981
#> 2 synthetic-002      0   male    1990-07
#> 3 synthetic-003      1   <NA>       <NA>
```

Notice three details. `active` became `1` and `0`, because that is how SQLite
stores logical values. Partial dates (`1981`, `1990-07`) stay as text, without
inventing the day. Whatever the resource lacks is `NA`.

Repeat the load. Nothing changes:

```r
second <- etl_run(file, view, con, "patients")
second$status
#> [1] "unchanged"
nrow(DBI::dbReadTable(con, "patients"))
#> [1] 3
DBI::dbDisconnect(con)
```

## Full walkthrough

A fictitious laboratory delivers two files: patients and glucose results. You
will load them into a database on disk, join them with SQL and receive a
second delivery. From here on, the blocks run in order, in the same R session.

### 1. Prepare the files

In practice you would already have them. Here we write them to a temporary
folder.

```r
folder <- file.path(tempdir(), "fhiretl-demo")
dir.create(folder)

f_patients <- file.path(folder, "patients.ndjson")
writeLines(c(
  '{"resourceType":"Patient","id":"p1","gender":"female","birthDate":"1984-03-02"}',
  '{"resourceType":"Patient","id":"p2","gender":"male","birthDate":"1990-07"}'
), f_patients)

f_glucose <- file.path(folder, "glucose-week1.ndjson")
writeLines(c(
  '{"resourceType":"Observation","id":"o1","status":"final","subject":{"reference":"Patient/p1"},"effectiveDateTime":"2026-01-05","valueQuantity":{"value":92.5,"unit":"mg/dL"}}',
  '{"resourceType":"Observation","id":"o2","status":"final","subject":{"reference":"Patient/p2"},"effectiveDateTime":"2026-01-06","valueQuantity":{"value":131,"unit":"mg/dL"}}'
), f_glucose)
```

### 2. Describe the columns you want

A view can be a JSON file, JSON text or an R list. Each column needs `name`,
`path` and `type`. The `column()` function only avoids repeating code.

```r
column <- function(name, path, type) list(name = name, path = path, type = type)

v_patients <- list(
  resourceType = "ViewDefinition", status = "active", resource = "Patient",
  select = list(list(column = list(
    column("id", "getResourceKey()", "id"),
    column("gender", "gender", "code"),
    column("birth_date", "birthDate", "date")
  )))
)

v_glucose <- list(
  resourceType = "ViewDefinition", status = "active", resource = "Observation",
  select = list(list(column = list(
    column("id", "getResourceKey()", "id"),
    column("patient_id", "subject.getReferenceKey(Patient)", "id"),
    column("date", "effective.ofType(dateTime)", "dateTime"),
    column("value", "value.ofType(Quantity).value", "decimal"),
    column("unit", "value.ofType(Quantity).unit", "string")
  )))
)
```

`getResourceKey()` gives the key of the resource itself.
`getReferenceKey(Patient)` gives the key of the patient it points to. With
those two columns you can join the tables.

### 3. Load both tables

```r
database <- file.path(folder, "laboratory.sqlite")
con <- DBI::dbConnect(RSQLite::SQLite(), database)

etl_run(f_patients, v_patients, con, "patients")$status
#> [1] "committed"
load1 <- etl_run(f_glucose, v_glucose, con, "glucose")
load1$status
#> [1] "committed"
load1$manifest$rows
#> [1] 2
```

Each call is a separate transaction. If the second fails, the first is already
saved.

### 4. Query with SQL

```r
DBI::dbGetQuery(con, "
  SELECT p.id, p.gender, g.date, g.value, g.unit
  FROM patients p JOIN glucose g ON g.patient_id = p.id
  ORDER BY g.date")
#>   id gender       date value  unit
#> 1 p1 female 2026-01-05  92.5 mg/dL
#> 2 p2   male 2026-01-06 131.0 mg/dL
```

### 5. The second delivery arrives

Each load must be **complete**. `etl_run()` replaces the table; it does not
add rows. Here the second file holds only what is new, so we pass both files
together.

```r
f_glucose2 <- file.path(folder, "glucose-week2.ndjson")
writeLines(
  '{"resourceType":"Observation","id":"o3","status":"final","subject":{"reference":"Patient/p1"},"effectiveDateTime":"2026-01-12","valueQuantity":{"value":98,"unit":"mg/dL"}}',
  f_glucose2)

show_error <- function(expr) {
  tryCatch({ expr; invisible(NULL) }, fhiretl_error = function(e) {
    cat("phase:  ", e$phase, "\nmessage:", conditionMessage(e), "\n")
  })
}

show_error(etl_run(c(f_glucose, f_glucose2), v_glucose, con, "glucose"))
#> phase:   checkpoint
#> message: A different managed snapshot exists; set replace = TRUE to replace it atomically.
```

The package replaces nothing without permission. Give it:

```r
load2 <- etl_run(c(f_glucose, f_glucose2), v_glucose, con, "glucose",
                 replace = TRUE)
load2$status
#> [1] "committed"
DBI::dbGetQuery(con, "SELECT patient_id, date, value FROM glucose ORDER BY date")
#>   patient_id       date value
#> 1         p1 2026-01-05  92.5
#> 2         p2 2026-01-06 131.0
#> 3         p1 2026-01-12  98.0
```

If you had passed only `f_glucose2`, the table would have a single row.

### 6. Check where the table came from

```r
record <- etl_checkpoint(con, "glucose")
record$resources
#> [1] 3
record$rows
#> [1] 3
length(record$source_sha256)
#> [1] 2
record$columns
#> [1] "id"         "patient_id" "date"       "value"      "unit"
```

## Checkpoints

When a load finishes, `etl_run()` stores a record in the `_fhiretl_state`
table of the same database. There is one per managed table and it describes
only the **last** committed load; it is not a history. The data and their
record are saved in the same transaction.

### What happens on each call

1. The files and the view are hashed.
2. Those hashes and the items in the next table form the `run_id`.
3. If there is already a record, the table is checked against it: columns,
   types, number of rows and content.
4. If the `run_id` matches, it returns `unchanged`. If it differs, it requires
   `replace = TRUE`.

### What changes the `run_id`

| Change | Needs `replace = TRUE`? |
|---|---|
| The content or order of the files | Yes |
| Compressing the same file (`.ndjson.gz`) | Yes: the compressed bytes are hashed |
| Only the name or folder of the file | No |
| The view | Yes |
| `batch_size` | Yes |
| `server` | Yes |
| The time zone of the session | Yes |
| The version of `fhiretl`, `fhirviews` or `RSQLite` | Yes |
| The JavaScript file of `fhirviews`, even with the same version | Yes |

The time zone counts because dates without a zone are compared in that of the
session. For scheduled jobs on several computers, fix `TZ` and `batch_size`.

```r
copy <- file.path(folder, "another-name.ndjson")
invisible(file.copy(f_patients, copy))
etl_run(copy, v_patients, con, "patients")$status
#> [1] "unchanged"

show_error(etl_run(f_patients, v_patients, con, "patients", batch_size = 500))
#> phase:   checkpoint
#> message: A different managed snapshot exists; set replace = TRUE to replace it atomically.
```

### Changes made by hand

The `content_sha256` hash covers values, types, duplicates and row order. If
someone edits the table, the next call stops, even with `replace = TRUE`:

```r
run_sql <- function(sql) invisible(DBI::dbExecute(con, sql))

run_sql("UPDATE patients SET gender = 'other' WHERE id = 'p2'")
show_error(etl_run(f_patients, v_patients, con, "patients", replace = TRUE))
#> phase:   checkpoint
#> message: Managed table content was changed after it was loaded; refusing to continue.
```

This stop is deliberate: that change may matter. First decide whether you want
to keep it. To discard it, drop the table and its record, and load again:

```r
invisible(DBI::dbWithTransaction(con, {
  run_sql("DROP TABLE patients")
  run_sql("DELETE FROM _fhiretl_state WHERE target = 'patients'")
}))
etl_run(f_patients, v_patients, con, "patients")$status
#> [1] "committed"
```

> **Be careful with that `DROP TABLE`.** You run it yourself, without the
> protection of `fhiretl`. If another table points to this one with
> `ON DELETE CASCADE` and foreign keys are enabled, SQLite will also delete
> its rows. Read the next section first.

The hash detects accidental changes. It does not stop someone who also edits
the record. `etl_checkpoint()` only reads the record; it does not check the
rows.

## Replacing a table with replace = TRUE

`replace = TRUE` gives permission to swap one managed load for another. The
process is:

1. The new data go into a temporary holding table, `_fhiretl_stage`.
2. The counts are compared and the files are checked again for changes.
3. The old table is dropped, the holding table takes its name and the record
   is renewed.
4. Everything is committed at once.

Until step 4, any failure leaves the previous table as it was.

`replace = TRUE` does **not** authorize:

- overwriting a table that `fhiretl` did not create;
- replacing a table edited by hand or with a changed schema;
- replacing a table that foreign keys depend on;
- breaking an SQL view that worked.

### Why a table with dependent foreign keys is refused

Replacing means dropping the old table. In SQLite, with foreign keys enabled,
`DROP TABLE` first deletes all its rows. If another table depends on it with
`ON DELETE CASCADE`, its rows **are deleted too**. This example uses only
SQLite, without `fhiretl`, to show the danger:

```r
trial <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
sql <- function(...) invisible(DBI::dbExecute(trial, paste0(...)))
sql("PRAGMA foreign_keys = ON")
sql("CREATE TABLE patients (id TEXT PRIMARY KEY)")
sql("CREATE TABLE samples (code TEXT, patient_id TEXT ",
    "REFERENCES patients(id) ON DELETE CASCADE)")
sql("INSERT INTO patients VALUES ('p1'), ('p2')")
sql("INSERT INTO samples VALUES ('m1', 'p1'), ('m2', 'p2')")

nrow(DBI::dbReadTable(trial, "samples"))
#> [1] 2
sql("DROP TABLE patients")
nrow(DBI::dbReadTable(trial, "samples"))
#> [1] 0
DBI::dbDisconnect(trial)
```

Both samples disappeared without any error. Creating `patients` again does not
bring them back. With foreign keys disabled there is no cascade, but samples
could be left pointing to patients that no longer exist. That is why `fhiretl`
refuses the replacement in both cases:

```r
run_sql("PRAGMA foreign_keys = ON")
run_sql("CREATE UNIQUE INDEX patients_id ON patients(id)")
run_sql("CREATE TABLE samples (code TEXT PRIMARY KEY, patient_id TEXT
         REFERENCES patients(id) ON DELETE CASCADE)")
run_sql("INSERT INTO samples VALUES ('m1', 'p1'), ('m2', 'p2')")

f_patients2 <- file.path(folder, "patients2.ndjson")
writeLines(c(readLines(f_patients),
  '{"resourceType":"Patient","id":"p3","gender":"female","birthDate":"2001"}'),
  f_patients2)

show_error(etl_run(f_patients2, v_patients, con, "patients", replace = TRUE))
#> phase:   checkpoint
#> message: Cannot replace a table referenced by a foreign key.
nrow(DBI::dbReadTable(con, "samples"))
#> [1] 2
```

Repeating the identical load is still allowed, because it drops nothing.

**The way out:** do not point foreign keys at a managed table. Store the key as
ordinary data and check the links with a query. If you already have the
foreign key, rebuild the dependent table without it. Back up the database
first and adapt the columns, keys and indexes to your case:

```r
invisible(DBI::dbWithTransaction(con, {
  run_sql("CREATE TABLE samples_new (code TEXT PRIMARY KEY, patient_id TEXT)")
  run_sql("INSERT INTO samples_new SELECT code, patient_id FROM samples")
  run_sql("DROP TABLE samples")
  run_sql("ALTER TABLE samples_new RENAME TO samples")
}))
```

### Indexes, triggers and views

Replacing the table loses its **indexes and triggers**. Save their statements
first and run them afterwards:

```r
objects <- DBI::dbGetQuery(con, "
  SELECT sql FROM sqlite_master
  WHERE tbl_name = 'patients' AND type IN ('index', 'trigger')
    AND sql IS NOT NULL")$sql
objects
#> [1] "CREATE UNIQUE INDEX patients_id ON patients(id)"

etl_run(f_patients2, v_patients, con, "patients", replace = TRUE)$status
#> [1] "committed"
for (statement in objects) DBI::dbExecute(con, statement)
```

Now check that every sample still has its patient. You are looking for a zero:

```r
DBI::dbGetQuery(con, "
  SELECT count(*) AS without_patient
  FROM samples s LEFT JOIN patients p ON p.id = s.patient_id
  WHERE p.id IS NULL")
#>   without_patient
#> 1               0
nrow(DBI::dbReadTable(con, "samples"))
#> [1] 2
```

**SQL views** are kept. If the new load changes the column names and a view
that worked no longer compiles, the whole load is rolled back. Only
compilation is checked, not whether the view still means the same.

## If a load fails halfway

You do not have to clean anything up. The previous table and its record are
still there, and the holding table disappears with the transaction.

```r
f_broken <- file.path(folder, "patients-broken.ndjson")
writeLines(c('{"resourceType":"Patient","id":"p9"}',
             '{"resourceType":"Patient","id":"p10"'), f_broken)

error <- tryCatch(
  etl_run(f_broken, v_patients, con, "patients", replace = TRUE),
  fhiretl_error = identity)
conditionMessage(error)
#> [1] "Each nonblank line must be a JSON FHIR resource object (not a Bundle)."
c(phase = error$phase, file = error$file_index, line = error$line)
#>   phase    file    line
#> "input"     "1"     "2"

nrow(DBI::dbReadTable(con, "patients"))
#> [1] 3
"_fhiretl_stage" %in% DBI::dbListTables(con)
#> [1] FALSE
```

What to do, in order:

1. **Read `phase`, `file_index` and `line`.** They tell you the phase, file and
   line where it stopped. The message never copies patient data.
2. **Fix the cause** at the source or download the file again.
3. **Repeat the same call.** There is no partial load to resume: it always
   starts from the beginning.
4. **If the R process closed** or the computer shut down, open the database
   again and repeat. SQLite undoes the pending transaction when it opens it.
   Do not delete or separately move the `-journal` or `-wal` files next to the
   database: SQLite may need them to recover it.
5. **If you do not know whether it finished**, look at `etl_checkpoint()`. If
   you repeat the call and get `unchanged`, the earlier load was committed.

For this document, a process that was replacing a table of 3 rows with one of
60,000 was forcibly ended (`kill -9`). On reopening the database, the 3 rows
and their record were there, and the repeat returned `unchanged`. That is a
single test on Linux; it does not cover power cuts or damaged disks.

A load of several tables is several transactions. If the third fails, the
first two remain committed. Repeat them all: those that did not change will
answer `unchanged`.

## Migrating from earlier loads

Version 0.2.0 reads the files with new rules, so loads made with an earlier one
ask for `replace = TRUE` **once**. If the table already has a content hash, the
package checks it before replacing. If it does not, follow this section.

Databases created with old revisions did not store the content hash. Without
it, there is no way to know whether someone edited the table, so the package
stops and asks you to load it again **once**.

Before you start:

1. Find the source files. The table is created again from them. Changes made
   by hand **will be lost without notice**, because an old record gives no way
   to detect them.
2. Back up the database.
3. Look for foreign keys pointing to the table. If there are any, the
   migration is refused too.
4. Save the statements of indexes and triggers.

This example removes the hash from the record to **simulate** an old database.
Do not do it with a database you care about.

```r
run_sql("UPDATE _fhiretl_state
  SET manifest_json = replace(manifest_json, 'content_sha256', 'old_field')
  WHERE target = 'glucose'")
files <- c(f_glucose, f_glucose2)
show_error(etl_run(files, v_glucose, con, "glucose"))
#> phase:   checkpoint
#> message: This checkpoint has no content hash, so the table cannot be verified; set replace = TRUE to load it again.
```

Copy the database, check that there are no dependent tables and migrate. To
see their names, change `count(*)` to `s.name`:

```r
backup <- DBI::dbConnect(RSQLite::SQLite(), file.path(folder, "backup.sqlite"))
RSQLite::sqliteCopyDatabase(con, backup)
DBI::dbDisconnect(backup)

DBI::dbGetQuery(con, "
  SELECT count(*) AS dependent_tables
  FROM sqlite_master AS s JOIN pragma_foreign_key_list(s.name) AS fk
  WHERE s.type = 'table'
    AND lower(fk.\"table\") IN ('glucose', '_fhiretl_state')")
#>   dependent_tables
#> 1                0

etl_run(files, v_glucose, con, "glucose", replace = TRUE)$status
#> [1] "committed"
etl_run(files, v_glucose, con, "glucose")$status
#> [1] "unchanged"
```

Then repeat without `replace`. The `unchanged` confirms that it is migrated.
This was also tested, outside this document, with a database created by the
earlier code (`89a2773`): it gave the same message and the same solution.

If you no longer have the source files, do not use `replace = TRUE`. Keep the
old table and load the new data under another table name.

```r
DBI::dbDisconnect(con)
```

## Function reference

| Function | What it does | Does it write? |
|---|---|---|
| [`etl_run()`](#etl_run) | Loads NDJSON into a SQLite table | Yes, in the database you give it |
| [`etl_checkpoint()`](#etl_checkpoint) | Reads the record of a managed table | No |

The other eight are in [Functions added in 0.2.0](#functions-added-in-020).

### `etl_run()`

<!-- no-run -->
```r
etl_run(files, view, con, table, batch_size = 10000L, replace = FALSE, server = NULL)
```

| Argument | What it accepts | Default |
|---|---|---|
| `files` | One or more local paths ending in `.ndjson` or `.ndjson.gz`. Order counts. No URLs or folders. | Required |
| `view` | A ViewDefinition: path to a JSON file, JSON text or R list. | Required |
| `con` | Open `RSQLite` connection with no transaction in progress. | Required |
| `table` | Name of 1 to 63 characters: starts with a lowercase letter, followed by lowercase letters, digits or `_`. It cannot start with `sqlite_` or `fhiretl_`. | Required |
| `batch_size` | Positive integer: maximum lines per block. A smaller value makes each block smaller and gives more of them. | `10000L` |
| `replace` | `TRUE` or `FALSE`. Allows replacing another managed load. | `FALSE` |
| `server` | One HTTP(S) base URL, or several that are aliases of the **same** server. | `NULL` |

It **returns** a list with two elements:

- `status`: `"committed"` if it saved data or `"unchanged"` if there was no
  need.
- `manifest`: the record of the load. Its fields are in
  [Output formats](#output-the-load-record).

If something fails, it raises an error of class `fhiretl_error` with the
fields `phase`, `block`, `line` and `file_index`. Unknown ones are `NULL`.

#### The `server` argument

Two different servers can each have a `Patient/p1` who are different people.
`server` says which one your files come from. No request is sent to that
address.

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
f_two <- tempfile(fileext = ".ndjson")
writeLines(c(
  '{"resourceType":"Observation","id":"o1","subject":{"reference":"https://a.example.invalid/fhir/Patient/p1"}}',
  '{"resourceType":"Observation","id":"o2","subject":{"reference":"https://b.example.invalid/fhir/Patient/p1"}}'
), f_two)
v_link <- list(
  resourceType = "ViewDefinition", status = "active", resource = "Observation",
  select = list(list(column = list(
    list(name = "id", path = "getResourceKey()", type = "id"),
    list(name = "patient_id", path = "subject.getReferenceKey(Patient)", type = "id")
  )))
)

show_error(etl_run(f_two, v_link, con, "links"))
#> phase:   transform
#> message: References span multiple servers. Set server to the source base URL before joining keys.
x <- etl_run(f_two, v_link, con, "links", server = "https://a.example.invalid/fhir")
#> Warning: References to other servers have no local key.
DBI::dbReadTable(con, "links")
#>   id patient_id
#> 1 o1         p1
#> 2 o2       <NA>
```

The reference to the other server becomes `NA`, with a warning. Process each
source separately. The record stores a hash of the address, not the address.

### `etl_checkpoint()`

<!-- no-run -->
```r
etl_checkpoint(con, table)
```

| Argument | What it accepts | Default |
|---|---|---|
| `con` | Open `RSQLite` connection | Required |
| `table` | Table name, with the same rules as in `etl_run()` | Required |

It **returns** the record as a list, or `NULL` if the table has none. It does
not create records or check the rows.

```r
etl_checkpoint(con, "links")$rows
#> [1] 2
is.null(etl_checkpoint(con, "does_not_exist"))
#> [1] TRUE
DBI::dbDisconnect(con)
```

### Functions added in 0.2.0

These eight go the other way: they read a table from a database and show the
FHIR resources that would come out of it. **They are previews**: they save
nothing and send nothing to a real server.

| Function | What it does | Needs |
|---|---|---|
| [`etl_stream_dbi()`](#etl_stream_dbi) | Reads a `SELECT` in blocks | The DBI driver of your database |
| [`etl_preview_fhir()`](#etl_preview_fhir) | Builds R4 resources from a `SELECT` | `fhirbuild` |
| [`etl_preview_mongo()`](#etl_preview_mongo) | The same, from a MongoDB collection | `fhirbuild`, `mongolite` |
| [`etl_preview_file()`](#etl_preview_file) (in development) | The same, from a local CSV or Parquet file | `fhirbuild`, `duckdb` 2.0.1 |
| [`etl_preview_structural()`](#etl_preview_structural) | `Patient` or `Observation` in DSTU2, STU3, R4B, R5 or R6 | `fhirbuild`, `fhircore` and the official model |
| [`etl_transaction_preview()`](#etl_transaction_preview) | Reviews a transaction `Bundle` before sending it | `httr2`, only with `execute = TRUE` |
| [`etl_source_registry()`](#etl_source_registry-and-etl_source_plan) | Lists 32 sources and what has been tested of each | — |
| [`etl_source_plan()`](#etl_source_registry-and-etl_source_plan) | Shows the entry of one source | — |

Those that read data or send something start in test mode: with
`dry_run = TRUE` (or `execute = FALSE`) they check the arguments and return a
plan, without running the query.

All the examples in this section use this fictitious table:

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
DBI::dbWriteTable(con, "people", data.frame(
  code = c("p1", "p2", "p3"),
  sex  = c("female", "male", "female"),
  born = c("1980-01-02", "1990-07-15", "2001-11-30")))
```

#### `etl_stream_dbi()`

Passes each block of rows to your function (`callback`). It does not keep the
rows.

```r
query <- "SELECT code, sex FROM people WHERE born >= ? ORDER BY code"
plan <- etl_stream_dbi(con, query, params = list("1985-01-01"))
plan$status
#> [1] "dry-run"

total <- 0
result <- etl_stream_dbi(con, query, params = list("1985-01-01"),
  callback = function(rows, block) total <<- total + nrow(rows),
  batch_size = 1, dry_run = FALSE)
result$status
#> [1] "read"
c(rows = result$rows, blocks = result$batches, total = total)
#>   rows blocks  total
#>      2      2      2
```

| Argument | What it accepts | Default |
|---|---|---|
| `con` | Open DBI connection, with a read-only account | Required |
| `query` | One `SELECT`, without semicolons. Never text written by third parties. | Required |
| `params` | List with the value of each placeholder | `list()` |
| `callback` | Function that receives the block and its number | `NULL` |
| `batch_size` | Maximum rows per block | `1000L` |
| `max_rows` | If the query gives more rows, it stops with an error | `100000L` |
| `dry_run` | `TRUE` returns the plan without running the query | `TRUE` |
| `strategy` | `"dbi-bind"`, or `"h2-rjdbc"` for the exact tested H2 | `"dbi-bind"` |

If it fails halfway, it does not undo what your `callback` has already done.
Checking that the text starts with `SELECT` does not make a query safe: a
`SELECT` can call functions that write.

#### `etl_preview_fhir()`

Each row gives one resource. The mapping is made with
`fhirbuild::build_mapping()`.

```r
mapping <- fhirbuild::build_mapping("Patient",
  fields = c(id = "code", gender = "sex", birthDate = "born"))
query <- "SELECT code, sex, born FROM people ORDER BY code"

first <- etl_preview_fhir(con, query, mapping, dry_run = FALSE,
                          include_bundle = TRUE)
first$status
#> [1] "offline-preview"
first$manifest$resources
#> [1] 3
bundle <- jsonlite::fromJSON(first$bundle_json, simplifyVector = FALSE)
str(bundle$entry[[1]]$resource)
#> List of 4
#>  $ resourceType: chr "Patient"
#>  $ id          : chr "p1"
#>  $ gender      : chr "female"
#>  $ birthDate   : chr "1980-01-02"
```

Keep `manifest` and pass it as `previous` next time to find out whether
something changed:

```r
again <- etl_preview_fhir(con, query, mapping, dry_run = FALSE,
                          previous = first$manifest)
again$reconciliation
#> [1] "identical"

changed <- DBI::dbExecute(con, "UPDATE people SET sex = 'other' WHERE code = 'p2'")
etl_preview_fhir(con, query, mapping, dry_run = FALSE,
                 previous = first$manifest)$reconciliation
#> [1] "collection-changed"
```

| `reconciliation` | Meaning |
|---|---|
| `first` | You did not pass `previous` |
| `identical` | Same resources and same content |
| `identities-changed` | Resources were added or removed |
| `collection-changed` | Same resources, different content |
| `engine-changed` | Same content, different version of `fhirviews` or `fhirbuild` |

A wrong value stops the whole preview. For example, a date that is not a date:

```r
changed <- DBI::dbExecute(con, "UPDATE people SET born = 'hello' WHERE code = 'p3'")
error <- tryCatch(etl_preview_fhir(con, query, mapping, dry_run = FALSE),
                  fhiretl_error = identity)
c(phase = error$phase, message = conditionMessage(error))
#>                                      phase
#>                                  "preview"
#>                                    message
#> "Construction or graph validation failed."
```

| Argument | What it accepts | Default |
|---|---|---|
| `con`, `query`, `params`, `strategy` | As in `etl_stream_dbi()`. Always add `ORDER BY`. | |
| `mapping` | Result of `fhirbuild::build_mapping()` | Required |
| `batch_size`, `max_rows` | Rows per block and in total | `1000L`, `10000L` |
| `dry_run` | `TRUE` returns only the plan | `TRUE` |
| `previous` | `manifest` of an earlier preview | `NULL` |
| `include_bundle` | `TRUE` adds the JSON in `bundle_json` | `FALSE` |
| `target_fhir_version` | `"R4"` or `"4.0.1"` | `"R4"` |
| `byte_limits` | Maximum bytes per field, row, block and in total | 1, 2, 8 and 64 MiB |
| `expected_engine_shas` | Exact commits required of `fhirviews` and `fhirbuild` | `NULL` |

It keeps all the resources in memory to check the references between them.
Expect about 1.4 seconds per thousand rows.

#### `etl_preview_mongo()`

Works like the previous one, but reads documents. Declare the type of each
field: `text`, `oid`, `decimal` or `date`. Absent, null, nested or list fields
stop the reading. This example needs a MongoDB server and was not run for this
document:

<!-- no-run -->
```r
people <- mongolite::mongo("people", url = "mongodb://127.0.0.1")
etl_preview_mongo(people,
  columns = c(code = "text", sex = "text", born = "text"),
  mapping = mapping, query = "{}", dry_run = FALSE)
```

#### `etl_preview_file()`

In development (0.2.0.9001), not in 0.2.0. Builds R4 resources from one local
CSV or Parquet file. It needs `fhirbuild` and exactly `duckdb` 2.0.1.

```r
file <- tempfile(fileext = ".csv")
writeLines(c("code,sex,seen", "demo-p1,female,2026-01-02T00:00:00Z",
             "demo-p2,male,2026-01-03T00:00:00Z"), file)
mapping <- fhirbuild::build_mapping("Patient", fields = c(id = "id", gender = "gender"))
columns <- c(id = "code", gender = "sex")   # output = column in the file

etl_preview_file(file, mapping, columns)$status
#> [1] "dry-run"
first <- etl_preview_file(file, mapping, columns, dry_run = FALSE)
first$manifest$resources
#> [1] 2
etl_preview_file(file, mapping, columns, dry_run = FALSE,
                 previous = first$manifest)$reconciliation
#> [1] "identical"
```

- You list the columns to use. An empty value in one of them stops the preview.
- Decimals and large integers keep their exact text. List UTC date-times in
  `utc_columns`; those without a time zone are refused in Parquet.
- CSV: comma, UTF-8, and a simple header without quotes. Parquet: no nested
  columns and no floating-point columns, even if you do not use them.
- DuckDB can open that file only: no other files, network or extensions.
- At most 64 MiB (16 by default) and 100,000 rows (10,000 by default).

#### `etl_preview_structural()`

Builds `Patient` or `Observation`, with a few fields, in versions other than
R4. It checks each resource against the official model, which you download
yourself. `source_scope` must start with `demo-`, as a reminder that it is only
for invented data; that name does not anonymize anything. For the same reason, every `id` must
start with `DEMO-`.

`engine_mode = "release"` requires these exact versions, installed from a
source package. If you installed them with `remotes::install_github()`, it
refuses them, because the installation records a commit. It does not accept the
development version of `fhirviews` either. In exchange, you do not have to
write the commits of each package.

This example needs the official R5 model, so it is not run with the rest of
the document. It was tested separately:

<!-- no-run -->
```r
folder <- "hl7.fhir.r5.core/package"  # official R5 model, already extracted
DBI::dbWriteTable(con, "trial", data.frame(code = "DEMO-1", sex = "female"))

etl_preview_structural(con, "SELECT code, sex FROM trial ORDER BY code",
  resource = "Patient", fields = c(id = "code", gender = "sex"),
  target_fhir_version = "5.0.0", model_directory = folder,
  source_scope = "demo-readme", engine_mode = "release",
  expected_versions = c(fhirviews = "0.6.0", fhirbuild = "0.2.0",
                        fhircore = "0.1.0"),
  expected_model_manifest =
    "sha256:f5f9b92e2c9556f82891795bf0d18b870019a4e296ea8b3d456efd440f95b2e1",
  dry_run = FALSE, include_resources = TRUE)$resource_json
#> [1] "{\"resourceType\":\"Patient\",\"id\":\"DEMO-1\",\"gender\":\"female\"}"
```

`expected_model_manifest` is the fingerprint of the model. The one above is that
of R5 5.0.0. To see that of another version, use
`fhirbuild::build_core_model(folder, version)$manifest_fingerprint`.

| Version | `target_fhir_version` | Extra `Observation` fields |
|---|---|---|
| DSTU2 | `"1.0.2"` | `comments` |
| STU3 | `"3.0.2"` | `comment`, `valueBoolean` |
| R4B | `"4.3.0"` | `valueBoolean`, `valueInteger` |
| R5 | `"5.0.0"` | The above, `subject.reference`, `effectiveDateTime` |
| R6 (draft) | `"6.0.0-snapshot1"` | `valueBoolean`, `valueInteger`, `organizer`, `statusReason.text` |

`Patient` always accepts `id`, `active`, `gender` and `birthDate`. All versions
of `Observation` accept `id`, `status`, `code.text` and `valueString`.

#### `etl_transaction_preview()`

Reviews an R4 transaction `Bundle` in which each entry is a `PUT` with
`ifMatch`, so as not to overwrite a version you have not seen.

```r
transaction <- '{"resourceType":"Bundle","type":"transaction","entry":[{
  "fullUrl":"https://server.example/fhir/Patient/p1",
  "resource":{"resourceType":"Patient","id":"p1","gender":"female"},
  "request":{"method":"PUT","url":"Patient/p1","ifMatch":"W/\\"1\\""}}]}'
review <- etl_transaction_preview(transaction, "https://server.example/fhir")
review$status
#> [1] "dry-run"
review$entries
#> [1] 1

error <- tryCatch(
  etl_transaction_preview(transaction, "https://server.example/fhir", execute = TRUE),
  fhiretl_error = identity)
conditionMessage(error)
#> [1] "Execution is restricted to a disposable HTTP loopback test service."
```

With `execute = TRUE` it only sends to a test server on your own computer
(`http://127.0.0.1:port/...`). There is no way to use it with a real server.

#### `etl_source_registry()` and `etl_source_plan()`

They read a list included in the package. They connect to nothing.

```r
sources <- etl_source_registry()
table(sources$status)
#>
#>                 planned     verified_db_preview verified_file_analytics
#>                      21                       8                       1
#>   verified_file_preview
#>                       2
sources$source[sources$db_preview_verified]
#> [1] "sqlite"     "postgresql" "mariadb"    "mysql"      "duckdb"
#> [6] "clickhouse" "mongodb"    "h2"

plan <- etl_source_plan("oracle")
plan$status
#> [1] "planned"
tryCatch(etl_source_plan("oracle", require_verified = TRUE),
         error = conditionMessage)
#> [1] "Source is planned; no synthetic integration evidence yet."
DBI::dbDisconnect(con)
```

`verified_db_preview` means that it was tested once, with invented data and one
specific version of the database. `planned` means that nothing has been tested.

## How it works and its place in the family

```mermaid
flowchart LR
  A[".ndjson or .ndjson.gz files"] --> B["Line-by-line review and hashes"]
  V["ViewDefinition"] --> C["fhirviews: resources to rows"]
  B --> C
  C --> D["Holding table"]
  D --> E{"Do counts and hashes match?"}
  E -- "Yes" --> F["Table + checkpoint, together"]
  E -- "No" --> G["Everything is undone"]
```

| Package | What it is for |
|---|---|
| [fhircore](https://github.com/f-slg/fhircore) | Shared version, identity and reference pieces |
| [fhirbuild](https://github.com/f-slg/fhirbuild) | Build FHIR resources from tables |
| [fhirviews](https://github.com/f-slg/fhirviews) | Turn FHIR resources into tables and query servers |
| **fhiretl** | Load those tables into SQLite with safety and provenance |
| [fhirstack](https://github.com/f-slg/fhirstack) | Check that the versions of the family are compatible |
| [fhircdm](https://github.com/f-slg/fhircdm) | Synthetic preview of FHIR to OMOP |
| [fhirsafe](https://github.com/f-slg/fhirsafe) | Pseudonymize resources and measure re-identification risk |

`fhiretl` only requires `fhirviews`. The previews also use `fhirbuild` and,
in one case, `fhircore`.

## Input and output formats

### Input: NDJSON

One resource per line, in UTF-8. This is the example file in the package:

```json
{"resourceType":"Patient","id":"synthetic-001","active":true,"gender":"female","birthDate":"1981"}
{"resourceType":"Patient","id":"synthetic-002","active":false,"gender":"male","birthDate":"1990-07"}
{"resourceType":"Patient","id":"synthetic-003","active":true}
```

LF or CRLF line endings, an initial BOM, blank lines and a last line without a
line break are accepted. These are rejected:

- lines that are not a JSON object with `resourceType`;
- types that do not exist in R4, and `Bundle`, `Binary` and `Parameters`, which
  do not hold one record per line;
- JSON keys repeated in the same object;
- invalid UTF-8, null bytes and incomplete Unicode sequences;
- lines over 16 MiB once decompressed;
- objects or lists nested more than 128 levels.

### Input: ViewDefinition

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

Every column must declare a simple type. Columns with `collection: true` are
not accepted.

| FHIR type | SQLite type |
|---|---|
| `boolean`, `integer`, `positiveInt`, `unsignedInt` | `INTEGER` |
| `decimal` | `REAL` |
| `base64Binary`, `canonical`, `code`, `date`, `dateTime`, `id`, `instant`, `markdown`, `oid`, `string`, `time`, `uri`, `url`, `uuid`, `xhtml` | `TEXT` |

If a patient has several names, use `forEach` in the view to get one row per
name:

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
f <- tempfile(fileext = ".ndjson")
writeLines('{"resourceType":"Patient","id":"p1","name":[{"family":"Fictitious"},{"family":"Invented"}]}', f)
v <- list(resourceType = "ViewDefinition", status = "active", resource = "Patient",
  select = list(
    list(column = list(list(name = "id", path = "getResourceKey()", type = "id"))),
    list(forEach = "name",
         column = list(list(name = "family", path = "family", type = "string")))))
x <- etl_run(f, v, con, "names")
DBI::dbReadTable(con, "names")
#>   id     family
#> 1 p1 Fictitious
#> 2 p1   Invented
DBI::dbDisconnect(con)
```

### Output: tables in the database

| Table | Content |
|---|---|
| The one you name | The data, with the columns of the view. No keys or indexes. |
| `_fhiretl_state` | The records: `target`, `run_id`, `manifest_json`, `format` |
| `_fhiretl_stage` | Temporary holding table. Nothing remains after a load. |

### Output: the load record

| Field | Content |
|---|---|
| `format` | Version of the record format: `1` |
| `run_id` | Hash that identifies the load |
| `table`, `resource` | Target table and resource type of the view |
| `input_policy` | Reading rules: `"ndjson-v3"` |
| `timezone` | Time zone of the session |
| `server_aware` | Whether the installed `fhirviews` supports `server` |
| `reference_server_sha256` | Hash of the `server` addresses, or `NULL` |
| `source_sha256` | One hash per file, in order |
| `view_sha256` | Hash of the view |
| `columns`, `fhir_types` | Columns and their FHIR types |
| `batch_size`, `blocks` | Size and number of blocks |
| `resources`, `rows` | Resources read and rows saved |
| `content_sha256` | Hash of the saved rows |
| `fhirviews_version`, `fhiretl_version`, `sqlite_adapter_version` | Versions used |
| `evaluator_js_sha256` | Hash of the JavaScript file of `fhirviews` |
| `fhirviews_git_sha` | Commit of `fhirviews`, if the installation recorded it |
| `decimal_storage` | Reminder that `decimal` is stored as a 64-bit number |
| `committed_at_utc` | Date and time of the load, in UTC |

`resources` counts **all** lines with a resource, including those of other
types. `rows` counts the rows obtained. That is why they can differ.

## Common errors

The messages do not include data from the file. Every one in this table was
really provoked in order to write it.

| Phase | Literal message | Cause | Solution |
|---|---|---|---|
| `input` | `Use an open RSQLite connection.` | Connection closed or to another database | Open one with `DBI::dbConnect(RSQLite::SQLite(), ...)` |
| `input` | `Supply existing local .ndjson or .ndjson.gz files.` | Mistyped path, URL or another extension | Check `file.exists()` and the extension |
| `input` | `Use a non-reserved lowercase table identifier (1-63 characters).` | Name with capitals, spaces or a reserved prefix | Use something like `lab_results` |
| `input` | `batch_size must be a positive integer.` | `0`, a decimal or `NA` | Use an integer, such as `5000` |
| `input` | `replace must be TRUE or FALSE.` | `NA` or another value | Use `TRUE` or `FALSE` |
| `input` | `Each nonblank line must be a JSON FHIR resource object (not a Bundle).` | Broken JSON, or a resource spread over several lines | Look at `line` and `file_index`; write one resource per line |
| `input` | `Use a known R4 row resource (not a Bundle, Binary, Parameters, abstract or unknown type).` | The type does not exist in R4 or does not hold one record | Correct `resourceType`; separate the resources of the `Bundle` |
| `input` | `Duplicate JSON object member names are not permitted.` | A key appears twice in the same object | Fix the program that writes the file |
| `input` | `Invalid UTF-8 input.` | File in Latin-1 or another encoding | Convert it to UTF-8 |
| `input` | `Raw NUL bytes are not permitted in NDJSON.` | Damaged file or UTF-16 | Export it again in UTF-8 |
| `input` | `A temporary SQLite object shadows a managed or reserved name.` | There is a temporary table with the same name | Drop it or use another name |
| `input` | `Supply one or more HTTP(S) base URLs for the same FHIR server.` | `server` without `http(s)://`, with a user or with `?` | Use `https://server.example/fhir` |
| `input` | `The installed fhirviews cannot scope references. Install a version with server support.` | `server` with `fhirviews` 0.5.1 or 0.6.0 | Install the revision given in [Installation](#installation) |
| `schema` | `The view must name a known R4 row resource type.` | `resource` is missing from the view or is mistyped | Write, for example, `Patient` |
| `schema` | `Declare a supported scalar FHIR primitive type for each named column.` | `type` is missing, the type is not simple, or there is `collection: true` | Declare a type from the [type table](#input-viewdefinition) |
| `transaction` | `Could not begin a transaction; ensure the connection has no active transaction.` | You called `dbBegin()` before | End that transaction and repeat |
| `transform` | `Input or strict ViewDefinition evaluation failed; load rolled back.` | A value does not fit its type, or a path gives several values | Look at `block`; review the data or use `forEach` |
| `transform` | `References span multiple servers. Set server to the source base URL before joining keys.` | There are references to several servers | Separate the sources and use `server` |
| `checkpoint` | `A different managed snapshot exists; set replace = TRUE to replace it atomically.` | Something in the [identity list](#what-changes-the-run_id) changed | Confirm that the change is right and use `replace = TRUE` |
| `checkpoint` | `Destination exists without a fhiretl checkpoint; refusing to overwrite.` | The table already existed and is not from `fhiretl` | Use another name |
| `checkpoint` | `Managed table content was changed after it was loaded; refusing to continue.` | Someone edited rows | See [Changes made by hand](#changes-made-by-hand) |
| `checkpoint` | `Managed table is missing or does not match its checkpoint; refusing automatic repair.` | Someone dropped the table or changed its columns or rows | Find out what happened. If the table no longer exists, delete its row from `_fhiretl_state` and load |
| `checkpoint` | `Cannot replace a table referenced by a foreign key.` | Another table depends on this one | Read [why it is refused](#why-a-table-with-dependent-foreign-keys-is-refused) |
| `checkpoint` | `This checkpoint has no content hash, so the table cannot be verified; set replace = TRUE to load it again.` | Database created with an earlier revision | See [Migrating](#migrating-from-earlier-loads) |
| `staging` | `Reserved staging table already exists; refusing to overwrite.` | There is a `_fhiretl_stage` table that is not from the load | Find out who created it; drop it only if you do not need it |
| `staging` | `Could not create typed staging table.` | Another process has the database locked | Close the other process and repeat |
| `publish` | `Could not publish data and checkpoint; load rolled back.` | Another connection was reading the database at commit | Close the open queries and repeat |
| `publish` | `Replacement would invalidate an existing SQL view.` | A view uses a column that disappears | Change or drop the view and repeat |

An example to see what the error contains:

```r
con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
f <- tempfile(fileext = ".ndjson")
writeLines(c('{"resourceType":"Patient","id":"a"}',
             '{"resourceType":"Patient","id":"b","active":"yes"}'), f)
error <- tryCatch(etl_run(f, view, con, "patients", batch_size = 1),
                  fhiretl_error = identity)
conditionMessage(error)
#> [1] "Input or strict ViewDefinition evaluation failed; load rolled back."
c(phase = error$phase, block = error$block)
#>       phase       block
#> "transform"         "2"
DBI::dbDisconnect(con)
```

Reading errors give the line. Evaluation errors give only the block. With
`batch_size = 1`, the block equals the line and helps you find it, although
the load will be slower.

## Frequently asked questions

**Can I add rows to a table?** No. Pass all the files together and use
`replace = TRUE`.

**Does it remove duplicate patients?** No. Two equal lines give two rows. It
does not decide whether two records are the same person either.

**What happens to lines of another resource type?** They are counted in
`resources` but give no rows. You can pass a mixed file with different views
and different tables.

**Does it validate FHIR?** No. It checks the shape of the JSON and the types
that the view needs, and that `resourceType` exists in R4. It does not check that
a date is real: `"birthDate":"hello"` is stored as text. The previews do reject
that date.

**Does it keep exact decimals?** Not always. `REAL` is a 64-bit binary number.
The trailing zero of `1.10` is lost.

**Does it work with DuckDB or PostgreSQL?** To store, no: only SQLite. To read,
the [previews](#functions-added-in-020) accept other databases.

**Can I read the database while it loads?** With the normal SQLite settings,
an open read in another connection can prevent the load from being committed,
and a write blocks it. In both cases the load is rolled back. Schedule loads
when nothing else is using the database.

**Can I send the FHIR resources to a server?** No. The previews only show them.
`etl_transaction_preview()` sends, and only to a test server on your computer.

**Can I drop `_fhiretl_state`?** Better not. Without it, `fhiretl` treats your
tables as not its own and refuses to replace them.

## Security and privacy

- `etl_run()` connects to no network. It reads local files and writes to the
  database you give it.
- The previews read from the connection that you open. Use a read-only account.
  No function asks for, stores or prints passwords.
- With `include_bundle = TRUE` or `include_resources = TRUE`, the result
  contains the data of each person.
- The database contains the data **unencrypted and not pseudonymized**.
  Protect it as you protect the source files.
- Hashes are not anonymity. Anyone with a candidate file can check whether it
  is the one you loaded. Treat the records as sensitive information.
- Error messages do not copy data, paths or database text. Your own code could,
  if it prints tables.
- Do not publish real data, credentials or databases on GitHub.

The package does not guarantee anonymity, legal compliance or clinical
validity. Read [SECURITY.md](SECURITY.md) to report a problem.

## Known limits

- `etl_run()` only loads local files into SQLite, and only by full replacement.
- Each table is one transaction. There is no transaction for several tables.
- Only the record of the last load is stored.
- It does not follow changes, versions or deletions of resources on a server.
- It does not validate profiles, terminologies or that references exist.
- It does not accept columns with lists or objects.
- `decimal` loses precision beyond what a 64-bit number can hold.
- On each call it reads the whole table again to check it. On large tables, an
  `unchanged` is not instant.
- The files must not change during the load. If they do, it is rolled back.
- The 16 MiB limit is per line. It does not limit total memory.
- The previews keep everything in memory, do not save checkpoints and do not
  validate clinical profiles.
- With `fhirviews` 0.5.1 or 0.6.0, two servers with the same identifier are mixed
  without notice.

## Status, versions and evidence

| What | Status |
|---|---|
| This revision | 0.2.0, in preparation |
| CRAN | Not published |
| Data used | Fictitious only |
| This document | Examples run with R 4.5.2 on Linux |
| Windows and macOS | The [check workflow](.github/workflows/R-CMD-check.yaml) includes them; see its result for your revision in [Actions](https://github.com/f-slg/fhiretl/actions) |

This version joins the 0.2.0 proposal
([`c646934`](https://github.com/f-slg/fhiretl/tree/c64693403fb1b0ef24b8477452f0848738b9a37e))
with the later corrections. The tests with PostgreSQL, MySQL, MariaDB, MongoDB,
ClickHouse and H2 were done on that proposal and have not been repeated here.
They are in **[docs/EVIDENCE.md](docs/EVIDENCE.md)**.

Changes are in [NEWS.md](NEWS.md) and plans in [ROADMAP.md](ROADMAP.md).

## Development and contributing

From a copy of the repository, with `testthat` and `RSQLite` installed:

```sh
R CMD build .
R CMD check --no-manual fhiretl_0.2.0.tar.gz
```

Read [CONTRIBUTING.md](CONTRIBUTING.md) before proposing a change. Use only
invented data. FHIRPath or ViewDefinition problems belong in
[fhirviews](https://github.com/f-slg/fhirviews/issues); the rest, in the
[fhiretl issues](https://github.com/f-slg/fhiretl/issues).

## How to cite

Always give the version and the commit, because several commits share a
number. The details are in [CITATION.cff](CITATION.cff):

> Salas Guerrero, Ronald Fabricio. *fhiretl: Transactional FHIR Analytics
> and Offline Construction Pipelines*. Version 0.2.0. https://github.com/f-slg/fhiretl

## License and trademarks

[HL7 FHIR R4](https://hl7.org/fhir/R4/) · [FHIR releases](https://hl7.org/fhir/directory.html) · [SQL on FHIR](https://sql-on-fhir.org/) · [DBI](https://dbi.r-dbi.org/) · [HL7 FHIR licensing and trademarks](https://hl7.org/fhir/R4/license.html)

Project code: [MIT](LICENSE.md); upstream standards, drivers and terminology retain their own licenses and attribution. HL7® and FHIR® are registered trademarks of Health Level Seven International. Their use here identifies the technical specification, not organizational affiliation or endorsement; no trademark permission or naming approval is asserted.

Author: Ronald Fabricio Salas Guerrero · [ORCID](https://orcid.org/0000-0001-5077-1522)
