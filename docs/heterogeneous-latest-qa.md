# Latest heterogeneous source regression (synthetic only)

QA branch from exact fhiretl runtime b07a3085ea22d09f749ba41f4b1524056eaba839.
Exact fhircore af19c2e66c9910ada47d05b273dc464cea5b518f, fhirbuild
5d9c4b6a7c03db4170782bd53c7e37a344498c77, fhirviews
8c5f4805699398f66080965fe4de7cf87510d8de installed before ETL, with
exact RemoteSha checks. No runtime source change or registry count change.

Official community service images use exact digests observed in earlier
successful CI logs: PostgreSQL 16.8
301bcb60b8a3ee4ab7e147932723e3abd1cef53516ce5210b39fd9fe5e3602ae
(run 51968403633), MySQL Community 8.4.5
679e7e924f38a3cbb62a3d7df32924b83f7321a602d3f9f967c01b3df18495d6
(run 51975411873), MongoDB 7.0.16
c630c59342c1493d50345136df2af14a76b9e827dd5316bfabee07a0880a5f3a
(run 51969229377). Disposable hosted local loopback-bound docker services,
only synthetic fixture data; no real or externally hosted DB, no proprietary
EULA acceptance or distribution of DB software. Prior exact R drivers
RPostgres1.5.0, RMariaDB1.4.0, mongolite4.1.0.

Read-only SQL transactions after synthetic fixture creation, exact bound query
with explicit text casts (BIGINT, high-precision DECIMAL, UTC timestamps),
NULL source read and null required identity refusal. Mongo ObjectId, Decimal128,
ISO UTC date, explicit projected null/missing and Double refusal. Each positive
graph checks exact wire text, strict literal JSON resource shape, local view
projection of identities and status, deterministic replay and row bound refusal.
This is structural/input and projection evidence, not clinical/base/profile or
terminology conformance. No FHIR destination writes, server contacts beyond
local test DBs, release/main change, or artifacts.
