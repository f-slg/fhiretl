# ADR 0005 — SQLite checkpoint integrity

A checkpoint's row count and column names are insufficient to detect
out-of-band edits. Record a typed multiset SHA-256 content digest at staging and
verify under the same SQLite transaction after publication and on every replay
or replacement. Canonical row encoding distinguishes null, integer, real
(SQLite printf), text (UTF-8 bytes as hex), BLOB; sorted rows preserve duplicates
and ignore physical order. Include declared types in digest seed and verify
PRAGMA table_info. Fixed 1000-row digest chunks; SQL sorting may require temp
storage, and replay now reads the entire managed table. Digests are sensitive
metadata and not cryptographic authentication against someone authorized to
alter both table and checkpoint. Legacy checkpoints without a digest fail
closed: rebuild into a new managed table and retire the old one after review.

SQLite analytic view decimal storage remains REAL (binary64): exact original
decimal lexical precision is NOT guaranteed, even if all destination digests
verify. An explicit high-precision regression documents this. The separate
DBI source -> fhirbuild preview tests exact decimal text, not SQL analytics.
Future exact analytic decimal contract needs end-to-end upstream extraction and
storage support, not an implicit cast from already-rounded doubles.

Literal JSON parsing now rejects file/URL expansion for NDJSON preflight,
checkpoint text and Mongo projection. All source query contracts are trusted
caller input and require source role permissions; lexical validation is not
read-only security enforcement. Row budgets do not currently guarantee a byte
or memory budget: the bounded preview retains sources before graph validation.
Future hard byte caps and BSON wrapper-vs-literal subdocument ambiguity tests
are mandatory prior to deployment. Also require exact engine API/SHA handshake
before combining multiple candidate versions with the same development version,
and source/facility/namespace identity reconciliation (including ambiguity and
1-to-many/many-to-one rules) before cross-facility merges.

## Superseded in 0.2.0

The merged 0.2.0 hashes rows in storage order, so reordering them also counts as
a change. Numbers are hashed by their 8 bytes, because SQLite prints them
differently from one version to another.
