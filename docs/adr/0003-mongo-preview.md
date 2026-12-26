# ADR 0003 — bounded MongoDB document preview

Separate adapter uses the mongolite `iterate()` projected find cursor, ordered
by _id, with an extra row to detect overflow rather than truncating. The JSON
cursor avoids ordinary BSON-to-R numeric simplification. Only declared required
top-level fields are accepted: text, ObjectId extended wrapper, finite
non-exponential Decimal128 extended wrapper, ISO UTC BSON date wrapper.
No automatic flattening, no missing/null substitution, no implicit Int64 or
Double coercion. Unsupported canonical date millisecond wrappers, arrays,
nested fields, nonfinite and exponent decimal values fail closed. This is
deliberately narrow; extension to canonical exact Int64 and full BSON data
model needs separate evidence. The driver may use relaxed Extended JSON, which
can erase numeric distinctions, so bare numeric JSON values are rejected.

The shared fhirbuild graph reconciles all bounded documents; no source or FHIR
write method is called. No stable snapshot under concurrent writes is promised;
caller must supply stable fixture/snapshot and a least-privilege read-only
collection. The caller owns connection; the driver has no exposed cursor close,
so iterator is released and garbage-collected when preview exits. Limit bounds
rows, not bytes: Mongo document size limits and process memory must be managed.
Default plan does not submit the find query (creating a mongolite collection
itself can connect). Protected metadata and optional payload as in DBI preview.

Integration lane pins the fhirviews/fhirbuild candidates and isolated MongoDB
7.0.16 service; read path only, setup inserts synthetic test fixtures. 
Primary driver reference: https://jeroen.github.io/mongolite/query-data.html
