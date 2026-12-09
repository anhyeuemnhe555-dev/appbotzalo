
# Live .onall adapter staging

The generator adds two small adapters without changing the body of allFilterCommand or existing .welcome/.goodbye handlers. Verify source hashes and use copies of the authorized Linux source:

node stage-live-onall-adapters.mjs live-group-filters.mjs live-group-original.mjs expected-sha.json NEW-STAGING-DIR

The JSON has filtersSHA256 and noticesSHA256. Output includes only new candidate copies. If a factory/state/write anchor is missing, duplicate, or differently placed, it fails before output. Do not work around a mismatch by cutting arbitrary source text.

The four supplied groups-setting keys use existing read(db,g,k) / write(db,g,k,true); supply exactly the live database object that legacy filter dispatcher passes to allFilterCommand.run, not another database or default. The notice factory accepts captureVerifiedOnAllNoticeAdapters, called once with a per-group getter and explicit ON setter for goodbye and welcome, using its existing dbx connection and notice upsert. These ports do not add/drop tables, change unrelated flags, emulate messages, or implement a global mode. Direct invocation of these narrow ports is not a substitute for authorization.

Wire the completed ports into the already staged BotZalo-OnAll handler, only after inspecting exact live-bridge13 and preview callsites:
1. Install candidate emitters in a safe copied tree. Capture notice ports by adding captureVerifiedOnAllNoticeAdapters to the existing groupExtras options. Keep the callback in bridge-owned scope.
2. Bind the true live settings db used by the current bridge at the specific .onall action. Combine createVerifiedOnAllFilterAdapters(actualFilterDb) and the captured two notice adapters via createOnAllEnabler. Supply the resulting function to createGroupAntispam as enableOnAll. If the db is available only in the legacy .run call, do not guess it: pass the typed context through the routed command from the same bridge or stop staging pending inspection. The old .onall on must not also execute; only one path handles requested ON.
3. Let existing explicit off/status continue through the legacy routing if not handled by the exact seven-group implementation. Do not claim status for blockspam or notices from the old four-filter card. Do not switch blockspam or notices OFF on an .onall event that wasn't an authorized ON operation. On the final staging branch, pass the exact touched/read-back list to the chosen card renderer or legacy say, never a hardcoded happy status.
4. Preserve existing group-admin + actual bot-admin + registered-group authorization and shared anti-spam instance; keep authenticated .removebot cleanup. Test both request paths against authorized copied production source and SQLite fixture, including role changes, scope and readback. This packet does not modify the existing deploy/restart mechanics.

Run node stage-live-onall-adapters.test.mjs for fixtures. No actions on real groups or production. Do not install/restart the active socket without separate owner authorization.
