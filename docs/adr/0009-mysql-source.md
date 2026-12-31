# ADR 0009 — Isolated MySQL Community source compatibility

MySQL is a distinct server family; MariaDB test success alone is not evidence
for MySQL. This separate branch uses official MySQL Community 8.4.5 image
index digest sha256:679e7e924f38a3cbb62a3d7df32924b83f7321a602d3f9f967c01b3df18495d6
(official Docker Hub: https://hub.docker.com/_/mysql/tags?name=8.4.5).
The synthetic CI service has ephemeral credentials and no real data.

A fixture contains three rows; a driver-bound SELECT filters exactly two
within an explicit read-only transaction and with UTC session timezone.
Server-side CHAR casts preserve unsigned BIGINT and exact DECIMAL values
(including beyond IEEE-754 integer precision). TIMESTAMP(3) is explicitly
formatted from the UTC session with millisecond precision. This does not
infer timezone for DATETIME or validate every MySQL SQL type. The pinned
fhirbuild/fhirviews offline R4 preview verifies source/resource counts, mapped
decimal lexical scale and time, byte/row bounds, batch repartition replay and
overflow cleanup. No remote writes or HAPI rerun. The tested configuration is
narrow; other versions, authentication modes, query plans and production
large-scale streaming remain open. Oracle and Microsoft SQL Server require
separate authorized licensed infrastructure; no proprietary images acquired.
