# Project Guidelines

## Dependency management

- Never update dependencies manually. Always use the appropriate package-management command, such as `cargo add` or `npm install`.

## Locale

- Prefer American English spellings, idioms, and written conventions.
- Prefer Customary units except in scientific settings.

## Performance

- Keep high-frequency SwiftUI state, such as hover and viewport tracking, as close to the affected view as possible. Do not publish row-level changes from a root view model.
- Never perform file I/O, image decoding, directory scans, database work, or expensive parsing on the main thread.
- Precompute stable render inputs and metadata once; do not repeat parsing or configuration construction from SwiftUI `body` evaluation.
- Debounce bursty events, cancel superseded work, coalesce observable updates, and publish results only when the latest operation completes.
- Keep unrelated database workloads on independent serialized connections or queues when slow background work could block interactive reads.
- Bound caches by both entry count and memory cost, and deduplicate concurrent work for the same key.
- When diagnosing a beachball, capture a process sample and verify the fix against the main-thread stack rather than relying only on perceived responsiveness.
