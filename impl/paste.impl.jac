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

impl humantime(s: str) -> tuple[int, str] {
    total = 0.0;
    i = 0;
    while i < len(s) {
        while i < len(s) and s[i].isspace() {
            i += 1;
        }
        if i >= len(s) {
            break;
        }
        j = i;
        while j < len(s) and s[j].isdigit() {
            j += 1;
        }
        if j == i {
            return (-1, "expected number at " + str(i));
        }
        k = j;
        while k < len(s) and s[k].isspace() {
            k += 1;
        }
        m = k;
        while m < len(s) and (s[m].isalpha() or s[m] == "µ") {
            m += 1;
        }
        unit = s[k:m];
        if not unit {
            return (-1, "time unit needed, for example " + s[i:j] + "sec or " + s[i:j] + "ms");
        }
        if unit not in units {
            return (
                -1,
                "unknown time unit \"" + unit + "\", supported units: ns, us/µs, ms, sec, min, hours, days, weeks, months, years (and few variations)",
            );
        }
        total += int(s[i:j]) * units[unit];
        i = m;
    }
    return (int(total * 1000), "");
}

impl sniff(data: bytes) -> tuple[str, str] {
    for (sig, at, m, ext) in magic {
        if data[at:at + len(sig)] == sig {
            return (m, ext);
        }
    }
    return ("", "");
}

impl extension(name: str) -> str {
    bits = name.split(".");
    start = 2 if bits[0] == "" else 1;
    return bits[-1] if len(bits) > start else "";
}

impl mime_of(name: str) -> str {
    for (m, rx) in overrides {
        if re.match(rx, name) {
            return m;
        }
    }
    ext = extension(name);
    return (mimetypes.guess_type("x." + ext)[0] if ext else None) or "application/octet-stream";
}

impl text_like(m: str) -> bool {
    return m.startswith("text/")
        or m.endswith("+xml")
        or m.endswith("+json")
        or m in ["application/toml", "application/yaml", "application/x-yaml", "application/javascript", "application/ecmascript", "application/json", "application/x-www-form-urlencoded", "application/x-javascript", "application/xml"];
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
    host: str
) -> Reply {
    if not allowed(auth, auth_tokens) {
        return say(401, "unauthorized\n");
    }
    expires_ms = 0;
    if expire.strip() {
        (d, err) = humantime(expire.strip());
        if err {
            return say(500, err);
        }
        expires_ms = int(time.time() * 1000) + d;
    }
    if not kind {
        return Reply(status=200, body="", ctype="");
    }
    header = filename.strip() if filename.strip().isascii() else "";
    if header {
        joined = posixpath.normpath(posixpath.join("/base", header));
        if not joined.startswith("/base/") {
            return say(500, header + " is outside of the base directory");
        }
        header = joined[len("/base/"):];
    }
    if kind in ["url", "oneshot_url"] {
        url = text.strip();
        if not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:\S+$", url) {
            return say(500, "relative URL without a base");
        }
        pname = header or kind;
    } else {
        if file is None or file.size == 0 {
            return say(400, "invalid file size");
        }
        (m, ext) = sniff(file.read()[:64]);
        if m and any(m == b or (b.endswith("/") and m.startswith(b)) for b in blacklist) {
            return say(415, "this file type is not permitted");
        }
        base = posixpath.basename(name) or "file";
        base = {"-": "stdin", ".": "file"}.get(base, base).replace(" ", "_");
        if not extension(base) {
            base = base + "." + (ext or "txt");
        }
        pname = header or base;
        url = "";
    }
    with guard {
        if find(pname) is not None {
            return say(409, "file already exists\n");
        }
        root.shared ++> Paste(
            name=pname,
            kind=kind,
            file=file,
            url=url,
            expires_ms=expires_ms,
            created=time.time(),
        );
    }
    shown = urllib.parse.quote(pname.replace(" ", "_"), safe="-_.~");
    return Reply(status=200, body="http://" + host + "/" + shown + "\n", ctype="");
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
    } elif text_like(m) {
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
