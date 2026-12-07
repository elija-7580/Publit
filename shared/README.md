# shared

What the iOS and Android apps share:

- `api/`: the app-facing OpenAPI documents of TransitGraphAPI (`transitgraph.json`) and SherlaneAPI (`sherlane.json`), copied from the server builds.
- `fixtures/`: recorded answers from those APIs, read by both apps' tests.

The string catalogs stay in `ios/Sources/Shared/` and are read by both builds.
