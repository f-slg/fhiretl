# Narrow Linux hard-link and effective-UID guard patch

Observed [CI run 52019999640](https://github.com/f-slg/fhiretl/actions/runs/52019999640), job 160841902340, exact tested runtime `1fc072e74ddd7363a2f4541864dc68d8540ebb32` on separate branch from persistent ledger `003f58a96c3d4452f09c57dfb933c89c4f5d4704`. First run green. Prior [adversarial review](https://github.com/f-slg/fhiretl/blob/qa/persistent-ledger-contention-review/docs/PERSISTENT-LEDGER-ADVERSARIAL-REVIEW.md) confirmed that the old runtime accepted a read-only checkpoint operation through a hardlinked synthetic database. No writes via alias were tested. SQLite [documents the alias/journal recovery risk](https://www.sqlite.org/howtocorrupt.html#multiple_links_to_the_same_file).

## Narrow patch

Only persistent fixture pathname guard and its documentation changed at runtime; public API, event contract, identity/content hashes, SQLite schema, state checkpoint and original in-memory/full-snapshot semantics unchanged. No generic source connector or new external package dependency.

- Linux fixed executable paths /usr/bin/stat and /usr/bin/id -u; fail closed if unavailable, exit/error or malformed metadata. [GNU stat](https://www.gnu.org/software/coreutils/manual/html_node/stat-invocation.html) without dereferencing links. Fixed metadata format device/inode/UID/link count/mode, fixed strictly bounded private path regex and quoted filenames after --. No arbitrary caller-controlled commands, SQL or option strings.
- Require effective UID ownership and private permission bits for directory and regular ledger/hot-journal files, exactly one hard link for each file (do not require directory nlink==1). Device/inode/UID/link count retained as decimal text and mode validated as hexadecimal bits to avoid losing large inode precision.
- Check directory and ledger pathname metadata before/after opening; fail closed on mismatch. Any present hot rollback journal must separately pass UID/type/private/link checks before recovery. If present before and after, compare metadata; a legitimate recovery may remove it. Creation snapshots directory ownership before initializing and verifies actual new ledger metadata after commit.
- These are pathname checks, **not** SQLite opened-file-descriptor binding, secure enclave or OS sandbox. They reject observed alias/foreign-owner cases, but cannot defeat all TOCTOU/same-UID namespace substitution, malicious mount or coordinated table+checkpoint rewrite. Unkeyed digest is integrity, magic is format ownership convention. No production durability guarantee.

## Actual regression evidence

| Test | Observed |
|---|---|
| Original 40 events / 20 keys and separate reopen/replay | PASS, 40 replayed; four conflict/stale/gap/delete decisions quarantined, raw payload absent |
| Actual hard-link alias of ledger.sqlite | Both original and second pathname refused while link count=2; read-only checkpoint attempts, **no alias publication**, remove alias and normal nlink=1 succeeds |
| Actual hot journal hard-link | SIGKILL process after staging 41 events before COMMIT; journal actually existed, link count=2 experiment refused before SQLite recovery, journal preserved; remove test alias (nlink=1) and reopen recovers exact prior 40-event checkpoint, new revision 41 commits |
| Lost acknowledgement after actual process commit | Actual revision 42 committed, child nonzero exit; reopened checkpoint proves 42, stale replay refused, fresh exact replay unchanged |
| Foreign UID file and directory | Actual root owner substitution in separately created synthetic private fixture rejected both file and directory; restored own UID; normal private owned single-link case passes |
| Two actual competing writers | Second refused in 0.463s observed local duration, old checkpoint visible, first commit 21, stale retry refused, fresh new commit 22, exact replay unchanged |
| Existing path/schema/magic/checkpoint guards, same-shape tamper and foreign table | PASS |
| Existing in-memory and strict input-guard expectations | 56 + 62, zero fail/warn/skip |

Exact source package installed with ordinary fhirviews 0.6.0 pin `364106e780db7719f5d8e84be09b21ceddd60be9`; builds/actual subprocess tests in verified no-egress Linux namespace. A test-only synthetic /tmp fixture was explicitly chowned to root and restored for owner mismatch evidence; no actual database/users touched. Hard-link experiments used test-created fixtures only, with no alias write and no journal recovery while hard linked. Result remains metadata-only synthetic local scope, not production CDC or crash/power-loss certification. No main/frozen/Firebird merge, release, tag or CRAN submission.
