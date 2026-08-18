# Deployment checklist

1. Compile with solc 0.8.20 or newer: `solc --bin --abi MedianOracle.sol`.
2. Choose constructor arguments before deploying:
   - `min_` / `max_`: accepted value range, `min_ < max_`.
   - `maxAge_`: freshness window in seconds; `0` only accepts same-block reports.
   - `minReports_`: how many fresh samples `median()` needs.
3. Deploy, then whitelist reporters with `addReporter`.
4. Check the ABI exposes `report(uint128)`, `median()`, `freshValues()`.
5. Sanity check: two reporters send 10 and 20, `median()` returns 15.

## Operational notes
- Rotating a reporter: `removeReporter` then `addReporter`; the old sample is
  deleted with the slot.
- Changing bounds leaves stored samples alone; they stay fresh until `maxAge`.
- Raising `minReports` above the reporter count makes `median()` revert until
  enough reporters submit again.
- Ownership is a single key; plan the handover before the first report.
