
# .onall staged integration

No bot or live group changes were made. This package is a companion to the hash-guarded .blockspam integration; it does not assume that aliases and state files from the historical Console download match the live runner.

.onall affects the current registered group only: .blockspam, .chantuc, .chanlink, .chanfile, .chananh, .goodbye, .welcome. Do not call any older "all" feature wholesale. Do not send chat messages to emulate each command or modify app-wide command captions/visibility. On denial no other dispatcher should handle this exact command.

Use group-antispam-onall.mjs in place of the canonical-only group-antispam.mjs when reaching verified integration. Construct createGroupAntispam with enableOnAll: createOnAllEnabler(adapters). Adapters must furnish precisely the six exported ONALL_LEGACY keys. Each read(group) returns a confirmed literal true/false from the actual runtime state, and each enable(group) calls only the existing idempotent per-group ON setter. Never emulate toggles via api.sendMessage and never target another group. Setters must use the same live source as individual group commands, honor access on the supplied exact group ID, and avoid changing unrelated flags. Where existing live state has an atomic six-flag update, prefer that transaction under the same lock, then read back the exact six flags.

Use the same exact message listener hook as .blockspam (before dispatch), same recheck of actual group admin and bot role, and same authenticated .removebot cleanup. The six adapters are intentionally missing until the real setter/getter names are available. With no adapters, the recognizer reports that .onall is unavailable and does not alter state. When a requested flag cannot be confirmed, do not activate blockspam as part of that .onall; report only verified flags. A synchronized explicit off cancels pending enable. Existing flags explicitly enabled before .onall are not disabled or rolled back. There is no mutation or restart command in this package.

Run node onall.test.mjs. Before any install, also run a copied-production runner fixture that checks its exact per-group state/readback and unrelated flags, then compare staged and installed SDK with a designated test group, separately authorized.
