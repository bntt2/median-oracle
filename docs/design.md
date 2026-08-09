# Design notes

## Goal
One contract, one job: turn a handful of reporter numbers into a single
median that a consumer reads in a view call.

## Storage
- `owner`, `bounds`, `maxAge`, `minReports` pack into two slots.
- `_reporters` is a plain array; removal swaps the last entry into the hole,
  so no tombstones accumulate and iteration stays tight.
- `_reporterIndex` is 1-based, so zero means "not a reporter".
- `_samples` keeps the latest sample per reporter, never a history.

## Median rules
- Only fresh samples count: `block.timestamp <= timestamp + maxAge`.
- A reported value of zero is valid; a stored timestamp of zero means the
  reporter has not submitted yet.
- Odd counts take the middle element, even counts average the two middle
  values with integer division.
- Fewer fresh samples than `minReports` reverts instead of guessing.

## Bounds
- Values are rejected, never clamped: a caller that ignores the range gets a
  revert, not a silently rewritten number.
- `setBounds` cannot invert the range; `min` stays strictly below `max`.

## Gas
- `report` writes one 32-byte slot plus one event.
- `median` is a view call: two passes over at most 64 reporters, then an
  insertion sort on the collected array.
- Keep the reporter set small; the cap exists so the loop stays predictable.

## Non-goals
- No outlier trimming, no weighted medians, no cross-contract calls.
- No upgrade path; deploy a new contract and migrate reporters if needed.
