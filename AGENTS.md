# AGENTS.md - packages/oaskit_channels

A standalone Apache-2.0 library; `usage-rules.md` is its user documentation. Nothing here names the consumer (`purity_test.exs`).

- Fault cases get their own example channels; the room channel's contract is the golden fixture's. `Example.Protocol` never shares a file with a channel: the stale-schema tests need channels left uncompiled.
- Keep the per-message path constant: one match, one `:persistent_term` read, the plugs, one `JSV.validate/3`, the handler. The boot never builds the spec.
- Component names never come from titles. Schema rules live only in `SchemaChecks`.
- Regenerate the golden fixture with `mix example.fixture` and review the diff.
