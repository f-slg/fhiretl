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

## Observed exact results

First run [52002161375](https://github.com/f-slg/fhiretl/actions/runs/52002161375) on QA source 222aa736613393eb7a3470d7be8fde508bf32d9b successfully initialized all services/dependencies and reached each positive exact lexical/strict JSON identity check, but the added QA view fixture used an auto-added id plus a duplicate id name. fhirviews correctly refused the duplicate ViewDefinition column, so complete tests were not recorded as successful. One harness-only correction switched to explicit resource_id/obs_status typed projection and checked intended refusal reasons; no runtime or pin change.

[Final run 52002562398](https://github.com/f-slg/fhiretl/actions/runs/52002562398) exact QA source `77bcf367ad84308eb04ec396776812465081d8e9`: all three service digest pulls exactly match prior logs, all three actual fixture cases passed.

| Engine / driver | Positive resources and exact values | Refusal checks |
|---|---|---|
| PostgreSQL 16.8 / RPostgres 1.5.0 | 2/3 rows, signed BIGINT 9223372036854775807, text DECIMAL 9007199254740993.01, UTC ms, NULL source read, 2 R4 Observation, strict shape and local view ID/status, identical replay. | Row-limit phase source, null required identity phase preview. |
| MySQL Community 8.4.5 / RMariaDB 1.4.0 | 2/3 rows, unsigned BIGINT 18446744073709551615, text DECIMAL 9007199254740993.01, UTC ms, NULL source read, 2 R4 Observation, strict shape and local view ID/status, identical replay. | Row-limit phase source, null required identity phase preview. |
| MongoDB 7.0.16 / mongolite 4.1.0 | 2 projected fixture ObjectIds, Decimal128 9007199254740993.01 and scale 72.00, UTC dates, 2 R4 Observation, strict shape and local view ID/status, identical replay. | Row limit, projected NULL, bare Double, missing weight: all phase mongo and expected reason. |

6 synthetic resource previews, 8 intended refusals. All prior known engine counts unchanged. SQL read-only transaction evidence pertains to fixture connections after data creation; no Mongo role/authentication claim. This is exact bounded source, construction, strict input and local analytics evidence, not FHIR clinical/semantic/profile conformance or institutional deployment. No production data, external DB, FHIR destination or assets, no main/release changes.
