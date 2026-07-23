# median-oracle

Median oracle for a small set of trusted reporters. Every sample is checked
against inclusive bounds, expires after `maxAge` seconds, and the aggregate is
the median of the fresh samples (even counts average the two middle values).

```
git clone https://github.com/bntt2/median-oracle
cd median-oracle
solc --bin --abi MedianOracle.sol
```

One file, no imports, solc 0.8.20 or newer.
