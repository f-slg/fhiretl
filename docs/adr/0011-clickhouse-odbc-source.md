# ClickHouse official ODBC source compatibility experiment

This branch adds a CI-only integration of the existing bounded DBI source and offline FHIR R4 preview. It uses a disposable official ClickHouse Linux/amd64 26.8.76.5 container on loopback, platform image manifest sha256:29a2d71d76dd570e9639b29ff2bbc7320525a526147d7d256bc9d4436306d0fe pinned from observed verified release, and official ClickHouse Unicode ODBC driver 1.7.0 with pinned SHA-256. No new HTTP adapter, production endpoints, secrets, live FHIR writes, or large uploaded artifacts.

Primary references:
- [Official ClickHouse Docker tags](https://hub.docker.com/r/clickhouse/clickhouse-server/tags)
- [Official ODBC driver](https://clickhouse.com/docs/concepts/features/connect-to-clickhouse/drivers/odbc)
- [Release and checksums](https://packages.clickhouse.com/odbc/)
- [Query permissions](https://clickhouse.com/docs/concepts/features/configuration/settings/permissions-for-queries)
- [Decimal types](https://clickhouse.com/docs/reference/data-types/decimal), [toDecimalString](https://clickhouse.com/docs/reference/functions/regular-functions/type-conversion-functions#todecimalstring).

The source query has no dynamic input. It projects all columns as text, using toString for unsigned integer and date and toDecimalString at the actual declared fixed scale (2) for Decimal, never Float64. The synthetic CI creates three immutable example rows and a separate role restricted to SELECT; the source account has conservative server result/execution limits. The read-only role is independently challenged with a test-only insert, and table count must stay unchanged. From two selected rows the preview must construct two synthetic R4 Observations and preserve exact small measurement decimals; the large UInt64/Decimal128 source values are reconciled before construction, not claimed as mapped clinical values. Tests check source counts, cursor cleanup, application row and payload byte limits, cross-batch replay, and exact dependency pins.

No broad ClickHouse/ODBC compatibility or prepared parameter support claim is made. The static query is trusted; arbitrary SQL is not accepted from users. The client driver may materialize result bytes before application budgets; server bounds and least privilege remain necessary. The fixture is stable, not a proof of transactional multi-query snapshot semantics. TLS/authentication and database deployment policy are not validated by this local demo.

Initial verified run: [51978146286](https://github.com/f-slg/fhiretl/actions/runs/51978146286), source commit 08061cce0a92fd8a016854a9b1891c7e6379d276. Server 26.8.76.5, R odbc 1.7.2, official Unicode ODBC archive 1.7.0 verified. All fixture assertions passed; full digest now pinned for reproducible subsequent runs.
