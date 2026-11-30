# rustypaste-jac — Design

Port of [orhun/rustypaste](https://github.com/orhun/rustypaste) v0.18.2 (a file/URL paste server) to Jac on neojac 0.5.6.
Same wire protocol: `curl -F file=@x.txt host/` works against both.

## Feature → abstraction

| rustypaste feature | Jac / neojac abstraction | Notes |
|---|---|---|
| `POST /` multipart upload (`file`, `oneshot`, `url`, `oneshot_url`) | `def:pub upload` endpoint + built-in `File` | Transport turns the multipart part into a `File` via `/__jac/files` (begin → pieces → done) and passes it as an arg |
| Stored pastes on disk | `node Paste` in `root.shared` holding a `File` field | The graph is the index; bytes live in the `local_files` plugin |
| `GET /{file}` serve, mime overrides, `?download=true` | `def:pub serve` returns metadata; transport streams `/__jac/files/<id>` | Raw-bytes response can't be returned from an endpoint (finding) |
| URL shortener (`url`) → 302 | `serve` returns `location`; transport writes 302 | |
| One-shot file / URL | `serve` calls `remove(p)` after first read; `sweep()` frees the bytes | |
| `expire` header (humantime) | Arg from header `h.expire`, stored `expires_ms` | |
| Expired-file cleanup (`delete_expired_files`) | `@schedule(interval=2.0)` walker-free function + `sweep()` | |
| `DELETE /{file}` with delete token | `def:pub drop(file, auth)` | |
| `auth_tokens`, `delete_tokens` | Env config (`RP_AUTH_TOKENS`, `RP_DELETE_TOKENS`) checked in `:pub` endpoints | No token-list auth in neojac (gap) |
| `GET /list`, `GET /version` | `def:pub` endpoints, flags from env | |
| Landing page | `landing.txt` read at start | |
| Rate limiting (not in original) | `@limit(uses=60, per=60.0)` on upload | Addition |
| Routing / plain-text errors | `rest_transport` plugin (interface v2) with a `routes` table in `jac.toml` | Reused from gotify-jac + multipart |

Not used: WebSocket walkers, byLLM, per-user `root` isolation — rustypaste has no users; all pastes are global (`root.shared`).
