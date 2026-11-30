impl say(status: int, body: str) -> Reply {
    return Reply(status=status, body=body, ctype=plain);
}

impl allowed(auth: str, tokens: list[str]) -> bool {
    if not tokens {
        return True;
    }
    words = auth.split();
    return bool(words) and words[-1] in tokens;
}

impl live -> list[Paste] {
    now = int(time.time() * 1000);
    return [p for p in [root.shared --> [?:Paste]] if p.expires_ms == 0 or p.expires_ms > now];
}

impl find(name: str) -> Paste | None {
    for p in live() {
        if p.name == name {
            return p;
        }
    }
    return None;
}

impl humantime(s: str) -> int {
    units = {
        "ms": 0.001,
        "s": 1,
        "sec": 1,
        "m": 60,
        "min": 60,
        "mins": 60,
        "h": 3600,
        "hr": 3600,
        "hour": 3600,
        "hours": 3600,
        "d": 86400,
        "day": 86400,
        "days": 86400,
        "w": 604800,
    };
    total = 0.0;
    for (n, u) in re.findall(r"(\d+)\s*([a-z]+)", s.lower()) {
        if u not in units {
            return -1;
        }
        total += int(n) * units[u];
    }
    return int(total * 1000) if total else -1;
}

impl mime_of(name: str) -> str {
    for (m, rx) in overrides {
        if re.match(rx, name) {
            return m;
        }
    }
    return "application/octet-stream";
}

impl index -> Reply {
    return say(200, landing);
}

impl version(auth: str) -> Reply {
    if not allowed(auth, auth_tokens) {
        return say(401, "unauthorized\n");
    }
    return Reply(status=200, body="0.18.2\n", ctype="");
}

impl listing(auth: str) -> Reply {
    if not allowed(auth, auth_tokens) {
        return say(401, "unauthorized\n");
    }
    out = [];
    for p in sorted(live(), key=lambda (x: Paste) -> str { return x.name; }) {
        if p.kind not in ["file", "url"] {
            continue;
        }
        out.append({
            "file_name": p.name,
            "file_size": p.file.size if p.file else None,
            "item_type": p.kind,
            "creation_date_utc": datetime.datetime.utcfromtimestamp(p.created).strftime(
                "%Y-%m-%d %H:%M:%S"
            ),
            "expires_at_utc": datetime.datetime.utcfromtimestamp(p.expires_ms / 1000).strftime(
                "%Y-%m-%d %H:%M:%S"
            )
                if p.expires_ms
                else None,
        });
    }
    return Reply(status=200, body=json.dumps(out, separators=(",", ":")), ctype="application/json");
}

impl upload(
    kind: str,
    name: str,
    file: File | None,
    text: str,
    expire: str,
    filename: str,
    auth: str,
    host: str,
) -> Reply {
    if not allowed(auth, auth_tokens) {
        return say(401, "unauthorized\n");
    }
    if not kind {
        return say(400, "invalid form field");
    }
    expires_ms = 0;
    if expire {
        d = humantime(expire);
        if d < 0 {
            return say(400, "invalid expire header");
        }
        expires_ms = int(time.time() * 1000) + d;
    }
    if kind in ["url", "oneshot_url"] {
        url = text.strip();
        if not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:\S+$", url) {
            return say(500, "relative URL without a base");
        }
        pname = filename or kind;
    } else {
        if file is None or file.size == 0 {
            return say(400, "invalid file size");
        }
        pname = (filename or name or "file").replace(" ", "_");
        if "." not in pname {
            pname = pname + ".txt";
        }
        if any(mime_of(pname).startswith(b) for b in blacklist) {
            return say(415, "this file type is not permitted");
        }
        url = "";
    }
    if find(pname) is not None {
        return say(409, "file already exists\n");
    }
    root.shared ++> Paste(
        name=pname, kind=kind, file=file, url=url, expires_ms=expires_ms, created=time.time()
    );
    return Reply(status=200, body="http://" + host + "/" + pname + "\n", ctype="");
}

impl serve(file: str, query: str, auth: str) -> Served {
    p = find(file);
    if p is None {
        return Served(status=404, body="file is not found or expired :(\n", ctype=plain);
    }
    if p.kind == "oneshot" or p.kind == "oneshot_url" {
        remove(p);
    }
    if p.url {
        return Served(status=302, location=p.url);
    }
    m = mime_of(p.name);
    if json.loads(query or "{}").get("download") == "true" {
        m = "application/octet-stream";
    } elif m == "text/plain" or m.startswith("text/") {
        m = plain;
    }
    return Served(file_id=p.file.id, ctype=m);
}

impl drop(file: str, auth: str) -> Reply {
    if not allowed(auth, delete_tokens) {
        return say(401, "unauthorized\n");
    }
    p = find(file);
    if p is None {
        return say(404, "file is not found or expired :(\n");
    }
    remove(p);
    return Reply(status=200, body="file deleted\n", ctype="");
}

impl expire_old {
    now = int(time.time() * 1000);
    for p in [root.shared --> [?:Paste]] {
        if p.expires_ms and p.expires_ms <= now {
            remove(p);
        }
    }
    sweep();
}
