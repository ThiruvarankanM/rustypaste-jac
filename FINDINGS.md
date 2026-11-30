# Findings — rustypaste-jac (neojac 0.5.6)

Result: **35/35 identical** responses vs real rustypaste 0.18.2 (status, content-type, Location, body) — `proof/compare.txt`.
Perf (`proof/bench.txt`, curl per request, localhost): upload 12.4 vs 10.5 ms, get 11.9 vs 10.9 ms; RSS 32 MB vs 16 MB.
Size: app 2 files (~300 lines Jac) + transport plugin reused from gotify-jac (+60 lines for multipart → Files).

## Abstraction gaps
| # | Finding | Impact | Workaround |
|---|---|---|---|
| A1 | `File` upload only via neojac's own 3-step protocol (`/__jac/files` begin → pieces → done). A standard `multipart/form-data` POST (what `curl -F` sends) can't reach an endpoint as a `File`. | Every existing upload client breaks | Transport parses multipart and replays the 3 steps through `handle()` |
| A2 | An endpoint can't return raw bytes / a `File` as the HTTP body. | Can't serve a download from an endpoint | Endpoint returns `{file_id, ctype}`; transport fetches `/__jac/files/<id>` and writes bytes |
| A3 | No way to free a `File`'s bytes now. `sweep()` keeps unreferenced files ≥1 hour. | Expired/deleted pastes still use disk for an hour (88 files left after 100 expired) | None — accepted |
| A4 | No static-token auth (config list of API keys). Auth plugins are user/session based. | `auth_tokens` / `delete_tokens` hand-checked in `:pub` endpoints | Env-var lists + `allowed()` helper |
| A5 | No redirect response from an endpoint. | URL shortener needs 302 + Location | Endpoint returns `location`; transport writes 302 |
| A6 | Endpoint return types must be sendable: `dict[str, any]` fails E1308. | Had to add an `obj Served` | Fine once known |

## Language / platform issues
| # | Finding |
|---|---|
| L1 | A running app renames its process to the app name (`rustypaste`), so it collides with the real binary's name in `pkill`/`ps`. Cost me one bad test run (old server kept the port; new one exited "Address already in use"). |
| L2 | `email.message.Message.iter_parts` is flagged E1030 (type stubs only know `Message`, not `EmailMessage`); `walk()` works. |
| L3 | Using a param named `text` next to a function `text()` gives E1023 "str is not callable" — expected shadowing, but the message doesn't point at the shadowing. |
| L4 | W3005 on `def live() ->` — empty parens not allowed; fine, but surprising after Python. |

## Agent friction
| # | Finding |
|---|---|
| F1 | No docs page shows a multipart upload end-to-end through a custom transport; had to infer the begin/piece/done calls from `apps/files`. |
| F2 | Route args in transport are untyped strings → JSON; a `File` arg had to be passed as its 3 fields. |

## What worked well
- `node Paste` with a `File` field: the graph is the index, bytes handled by `local_files` — zero storage code.
- `@schedule(interval=2.0)` expiry worked first try; one-shot = `remove(p)` after serve.
- `@limit` on upload: one line.
- Reusing gotify-jac's transport plugin: 35/35 parity in ~40 minutes.
