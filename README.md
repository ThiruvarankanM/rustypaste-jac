# rustypaste-jac

[rustypaste](https://github.com/orhun/rustypaste) (Rust file/URL paste server) rebuilt in Jac on neojac 0.5.6. Same HTTP API — `curl -F file=@x.txt` works unchanged.

```sh
JAC_RUSTYPASTE_LISTEN=127.0.0.1:8702 RP_AUTH_TOKENS=tok RP_DELETE_TOKENS=del neojac run rustypaste
curl -H "Authorization: tok" -F file=@notes.txt http://127.0.0.1:8702/
curl -H "Authorization: tok" -F url=https://example.com http://127.0.0.1:8702/
curl -H "Authorization: tok" -H "expire: 10min" -F oneshot=@secret.txt http://127.0.0.1:8702/
```

Features: file / url / oneshot / oneshot_url pastes, `expire` + `filename` headers, delete tokens, `/list`, `/version`, mime overrides, `?download=true`, auto-expiry.

- `paste.jac`, `impl/paste.impl.jac` — the app
- `plugins/rest_transport` — routes + multipart → `File`
- `DESIGN.md` — feature → abstraction map
- `FINDINGS.md` — gaps & issues
- `proof/` — `compare.py` (35/35 vs real rustypaste), `edge.py` (56/56 edge cases + concurrency), `restart.sh`, `bench.py`

Run proof: `proof/restart.sh && python3 proof/edge.py`
