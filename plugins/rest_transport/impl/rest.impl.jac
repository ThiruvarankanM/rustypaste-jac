impl Handler.do_GET {
    answer(self);
}

impl Handler.do_POST {
    answer(self);
}

impl Handler.do_PUT {
    answer(self);
}

impl Handler.do_DELETE {
    answer(self);
}

impl Handler.do_HEAD {
    answer(self);
}

impl Handler.log_message(format: str, *args: any) {
    return;
}

impl RestTransport.open(host: dyn Host) {
    return;
}

impl RestTransport.send(address: str, r: Request, seconds: float) -> Response {
    u = urllib.parse.urlsplit(address);
    conn = http.client.HTTPConnection(u.hostname, u.port, timeout=seconds);
    conn.request(r.method, r.path, body=r.body, headers=r.headers);
    resp = conn.getresponse();
    return reply(resp.status, resp.getheader("Content-Type", ""), resp.read());
}

impl RestTransport.claim(address: str) -> Claim {
    host = address.rsplit(":", 1);
    try {
        srv = http.server.ThreadingHTTPServer((host[0], int(host[1])), Handler);
    } except OSError as e {
        raise CannotListen(reason=str(e.strerror));
    }
    return HttpClaim(srv=srv);
}

impl RestTransport.listen(
    claim: Claim,
    handle: Callable[[Request], Response],
    ticks: list[Tick],
    listening: Callable[[int], None] | None,
) {
    if not isinstance(claim, HttpClaim) {
        return;
    }
    srv = claim.srv;
    served["handle"] = handle;
    served["routes"] = [parse_route(r) for r in self.routes];
    threading.Thread(target=srv.serve_forever, args=(0.05,), daemon=True).start();
    if listening is not None {
        listening(srv.server_port);
    }
    due = {t.name: time.time() for t in ticks};
    while True {
        for t in ticks {
            if time.time() >= due[t.name] {
                t.run();
                due[t.name] = time.time() + t.every;
            }
        }
        while served["work"] {
            served["work"].pop(0)();
        }
        time.sleep(0.05);
    }
}

impl RestTransport.on_loop(work: Callable[[], None]) {
    served["work"].append(work);
}

impl RestTransport.serving -> bool {
    return "handle" in served;
}

impl RestTransport.serves_paths -> bool {
    return True;
}

impl parse_route(spec: str) -> Route {
    left = spec.split("=", 1)[0].strip().split(" ");
    right = spec.split("=", 1)[1].strip();
    target = right.split("(")[0].strip();
    args = [a.strip() for a in right.split("(")[1].rstrip(")").split(",") if a.strip()]
        if "(" in right
        else [];
    return Route(method=left[0], parts=left[1].strip("/").split("/"), target=target, args=args);
}

impl route_args(r: Route, method: str, parts: list[str]) -> dict[str, str] | None {
    if r.method != method or len(r.parts) != len(parts) {
        return None;
    }
    got: dict[str, str] = {};
    for (want, have) in zip(r.parts, parts) {
        if want.startswith("{") {
            got[want[1:-1]] = urllib.parse.unquote(have);
        } elif want != have {
            return None;
        }
    }
    return got;
}

impl body_of(ctype: str, raw: bytes) -> any {
    if not raw {
        return {};
    }
    if "application/x-www-form-urlencoded" in ctype or "multipart/form-data" in ctype {
        return {
            k: v[0]
            for (k, v) in urllib.parse.parse_qs(raw.decode(), keep_blank_values=True).items()
        };
    }
    return json.loads(raw.decode());
}

impl fail(status: int, text: str, desc: str) -> Response {
    return reply(status, "text/plain; charset=utf-8", desc.encode());
}

impl reply(status: int, ctype: str, body: bytes) -> Response {
    return Response(
        status=status, ctype=ctype, body=body, headers={}, events=None, pieces=None, length=-1
    );
}

impl credentials(headers: dict[str, str], query: str) -> dict[str, str] {
    auth = headers.get("authorization", "");
    key = headers.get("x-gotify-key", "");
    if not key {
        key = urllib.parse.parse_qs(query).get("token", [""])[0];
    }
    if not key and auth.lower().startswith("bearer ") {
        key = auth[7:].strip();
    }
    basic = "";
    if auth.lower().startswith("basic ") {
        try {
            basic = base64.b64decode(auth[6:].strip()).decode();
        } except Exception {
            basic = "";
        }
    }
    return {"key": key, "basic": basic};
}

impl arg_value(spec: str, vals: dict[str, any], headers: dict[str, str]) -> tuple[str, str] {
    if "=" not in spec {
        return (spec, vals.get(spec, ""));
    }
    (name, src) = spec.split("=", 1);
    src = src.strip();
    if src.startswith("h.") {
        return (name.strip(), headers.get(src[2:].lower(), ""));
    }
    return (name.strip(), vals.get(src, ""));
}

impl answer(h: any) {
    u = urllib.parse.urlsplit(h.path);
    n = int(h.headers.get("Content-Length", "0") or "0");
    raw = h.rfile.read(n) if n else b"";
    headers: dict[str, str] = {str(k).lower(): str(v) for (k, v) in h.headers.items()};
    parts = u.path.strip("/").split("/");
    method = "GET" if h.command == "HEAD" else h.command;
    client = h.client_address[0];
    for r in served["routes"] {
        got = route_args(r, method, parts);
        if got is None {
            continue;
        }
        vals: dict[str, any] = dict(got);
        vals["query"] = json.dumps({k: v[0] for (k, v) in urllib.parse.parse_qs(u.query).items()});
        if "kind" not in r.args {
            write(h, call_route(r, vals, headers, client));
            return;
        }
        ctype = headers.get("content-type", "");
        if not ctype {
            write(h, fail(400, "", "Could not find Content-Type header"));
            return;
        }
        if not ctype.lower().startswith("multipart/") {
            write(h, fail(415, "", "Parsed Content-Type did not have 'multipart' top-level media type"));
            return;
        }
        fields = multipart(ctype, raw);
        if not fields {
            fields = [{"kind": "", "name": "", "data": b""}];
        }
        out = b"";
        for part in fields {
            if part["kind"] not in ["", "file", "oneshot", "url", "oneshot_url"] {
                write(h, fail(400, "", "invalid form field"));
                return;
            }
            vals["kind"] = part["kind"];
            vals["name"] = part["name"];
            vals["text"] = "";
            vals["file"] = None;
            if part["kind"] in ["url", "oneshot_url"] {
                vals["text"] = part["data"].decode("utf-8", "replace");
            } elif part["data"] {
                vals["file"] = keep_file(part["data"], "application/octet-stream", r.target, client);
                if "rejected" in vals["file"] {
                    write(h, reply(413, "", b"upload limit exceeded"));
                    return;
                }
            }
            resp = call_route(r, vals, headers, client);
            if resp.status != 200 {
                write(h, resp);
                return;
            }
            out += resp.body;
        }
        write(h, reply(200, "", out));
        return;
    }
    if not u.path.startswith("/__jac") {
        known = any(route_args(r, r.method, parts) is not None for r in served["routes"]);
        write(h, reply(405 if known else 404, "", b""));
        return;
    }
    req = Request(method=h.command, path=u.path, query=u.query, headers=headers, body=raw, client=client);
    write(h, served["handle"](req));
}

impl call_route(r: Route, vals: dict[str, any], headers: dict[str, str], client: str) -> Response {
    args = {
        a.split("=")[0].strip(): vals.get(a.strip(), None)
            if "=" not in a
            else arg_value(a, vals, headers)[1]
        for a in r.args
    };
    fwd: dict[str, str] = dict(headers);
    fwd["content-type"] = "application/json";
    req = Request(
        method="POST",
        path="/__jac/call/" + "/".join(r.target.split(".")),
        query="",
        headers=fwd,
        body=json.dumps({"args": args}).encode(),
        client=client,
    );
    return unwrap(served["handle"](req));
}

impl unwrap(resp: Response) -> Response {
    if resp.events is not None or resp.pieces is not None {
        return resp;
    }
    try {
        env = json.loads(resp.body.decode()) if resp.body else {};
    } except ValueError {
        return resp;
    }
    if env.get("ok") {
        data = env.get("data");
        if isinstance(data, dict) and "location" in data and "file_id" in data {
            if not data["location"] and not data["file_id"] {
                return reply(data["status"], data["ctype"], data["body"].encode());
            }
            if data["location"] {
                r = reply(302, "", b"");
                r.headers = {"Location": data["location"]};
                return r;
            }
            got = served["handle"](
                Request(
                    method="GET",
                    path="/__jac/files/" + data["file_id"],
                    query="",
                    headers={},
                    body=b"",
                    client="127.0.0.1",
                ),
            );
            body = got.body if got.pieces is None else b"".join(got.pieces);
            return reply(200, data["ctype"], body);
        }
        if isinstance(data, dict) and set(data.keys()) == {"status", "body", "ctype"} {
            return reply(data["status"], data["ctype"], data["body"].encode());
        }
        return reply(200, "application/json", json.dumps(data).encode());
    }
    if resp.status == 429 {
        r = fail(429, "Too Many Requests", str(env.get("detail", "")));
        r.headers = {k: v for (k, v) in (resp.headers or {}).items() if k.lower() == "retry-after"};
        return r;
    }
    if env.get("kind") == "rejected" and "more than" in str(env.get("detail", "")) {
        return reply(413, "", b"upload limit exceeded");
    }
    if env.get("kind") == "rejected" {
        return fail(
            401,
            "Unauthorized",
            "you need to provide a valid access token or user credentials to access this api",
        );
    }
    return fail(
        resp.status if resp.status >= 400 else 500,
        "Internal Server Error",
        str(env.get("detail", "")),
    );
}

impl write(h: any, resp: Response) {
    h.send_response(resp.status);
    streaming = resp.events is not None or resp.pieces is not None;
    if resp.events is not None or resp.ctype {
        h.send_header("Content-Type", "text/event-stream" if resp.events is not None else resp.ctype);
    }
    for (k, v) in (resp.headers or {}).items() {
        h.send_header(k, v);
    }
    if streaming {
        h.send_header("Cache-Control", "no-cache");
        h.end_headers();
        if h.command == "HEAD" {
            return;
        }
        try {
            for chunk in (resp.events if resp.events is not None else resp.pieces) {
                h.wfile.write(chunk);
                h.wfile.flush();
            }
        } except (BrokenPipeError, ConnectionResetError) {
            return;
        }
        return;
    }
    h.send_header("Content-Length", str(len(resp.body)));
    h.end_headers();
    if h.command != "HEAD" {
        h.wfile.write(resp.body);
    }
}

impl multipart(ctype: str, raw: bytes) -> list[dict[str, any]] {
    msg = email.parser.BytesParser(policy=email.policy.HTTP).parsebytes(
        b"Content-Type: " + ctype.encode() + b"\r\n\r\n" + raw
    );
    out: list[dict[str, any]] = [];
    for part in msg.walk() {
        if part.is_multipart() {
            continue;
        }
        out.append({
            "kind": part.get_param("name", header="content-disposition") or "",
            "name": part.get_filename() or "",
            "data": part.get_payload(decode=True) or b"",
        });
    }
    return out;
}

impl call_jac(method: str, path: str, query: str, body: bytes, client: str) -> any {
    got = served["handle"](
        Request(
            method=method,
            path=path,
            query=query,
            headers={
                "content-type": "application/json"
                    if method == "POST" and not query.count("at=")
                    else "application/octet-stream",
            },
            body=body,
            client=client,
        ),
    );
    env = json.loads(got.body.decode());
    return env.get("data") if env.get("ok") else {"rejected": env.get("detail", "")};
}

impl keep_file(data: bytes, ctype: str, target: str, client: str) -> dict[str, any] {
    q = "for=" + "/".join(target.split("."));
    began = call_jac(
        "POST", "/__jac/files", q, json.dumps({"size": len(data), "ctype": ctype}).encode(), client
    );
    if "rejected" in began {
        return began;
    }
    fid = began["id"];
    piece = int(began["piece"]);
    at = 0;
    while at < len(data) {
        call_jac("POST", "/__jac/files/" + fid, q + "&at=" + str(at), data[at:at + piece], client);
        at += piece;
    }
    return call_jac("POST", "/__jac/files/" + fid + "/done", q, b"", client);
}
