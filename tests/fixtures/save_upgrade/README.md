# Native save-upgrade fixtures

These are unmodified `CVPITEM1` strings from isolated historical saves. Each contains a 20-byte native Base.Rope frame, registry 1547, condition 10. Only the item frames and numeric metadata are included. Whole journals can contain player identifiers and stay outside the repository.

| Fixture | Source | Item ID | Native frame SHA-256 |
|---|---|---:|---|
| [rope-249.txt](rope-249.txt) | MP072 prototype backup, 42.21, 2026-10-29 | 286250744 | `ff231ee960e3c6eaa9d6c98cfe720be9b93ce58f5ad36fbf384e6a6ddf24f09b` |
| [rope-251.txt](rope-251.txt) | 0.8.3 SP lab, 42.22.2, 2026-11-21 | 919282147 | `8566cbab9fb336d7b53b721e98a8e2eaad896b6902fc3656098fe288f45f8006` |

The 249 journal was 19,126 bytes with 24 items, SHA-256 `fedd13ad90434e66c637660564b7315c31191484de32f71dc7876268f0cbf957`. The 251 journal was 2,339 bytes with one item, SHA-256 `f9b296cc995aedbb3726fe14db227106715c97f942e9deb81d239962eb4500d1`.

[ValidateSaveUpgrade.java](../../ValidateSaveUpgrade.java) decodes into a prepared unowned target. Production code still requires native registry and factory checks. Live ownership and the full WorldDictionary need separate in-game verification.

On 42.23.0 the validator builds synthetic Kahlua journals with a 249 header and a mixed 251 header containing both item versions. It checks read, exact backup, normal rewrite to 253, reload, invalid versions, corruption and failed writes. Full historical journals can be supplied as optional read-only inputs using repeated `--ledger` flags. The validator works on temporary copies. See [build commands](../../../docs/DEVELOPMENT.md) and [results](../../../docs/COMPATIBILITY_42_23.md).
