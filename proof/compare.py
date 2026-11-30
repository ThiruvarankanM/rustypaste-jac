import json, re, subprocess, sys, time

REF, JAC = "localhost:8701", "localhost:8702"
T = ["-H", "Authorization: basic tok"]

def curl(host, args):
    out = subprocess.run(["curl", "-s", "-D", "-", "-o", "/tmp/rp_body", *args], capture_output=True, text=True, cwd="fx").stdout
    body = open("/tmp/rp_body", "rb").read()
    head = [l.strip() for l in out.splitlines()]
    status = int(head[0].split()[1])
    hdr = {l.split(":", 1)[0].lower(): l.split(":", 1)[1].strip() for l in head[1:] if ":" in l}
    return status, hdr.get("content-type", ""), hdr.get("location", ""), body

def norm(b, host):
    s = b.decode("utf-8", "replace").replace(host, "HOST")
    s = re.sub(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d", "DATE", s)
    if s.startswith("[{"):
        s = json.dumps(sorted(json.loads(s), key=lambda x: x["file_name"]))
    return s

cases = [
    ("landing", "GET", "/", []),
    ("version no auth", "GET", "/version", []),
    ("version", "GET", "/version", T),
    ("upload no auth", "POST", "/", ["-F", "file=@a.txt"]),
    ("upload file", "POST", "/", T + ["-F", "file=@a.txt"]),
    ("upload duplicate", "POST", "/", T + ["-F", "file=@a.txt"]),
    ("get file", "GET", "/a.txt", T),
    ("get file download", "GET", "/a.txt?download=true", T),
    ("head file", "HEAD", "/a.txt", T),
    ("get missing", "GET", "/nope.txt", T),
    ("bad form field", "POST", "/", T + ["-F", "foo=@a.txt"]),
    ("empty file", "POST", "/", T + ["-F", "file=@empty.txt"]),
    ("filename header", "POST", "/", T + ["-H", "filename: renamed.txt", "-F", "file=@a.txt"]),
    ("get renamed", "GET", "/renamed.txt", T),
    ("spaces in name", "POST", "/", T + ["-F", "file=@my file.txt"]),
    ("get spaced", "GET", "/my_file.txt", T),
    ("binary png", "POST", "/", T + ["-F", "file=@img.png"]),
    ("get png bytes", "GET", "/img.png", T),
    ("url shortener", "POST", "/", T + ["-F", "url=https://example.com/x"]),
    ("follow url", "GET", "/url", T),
    ("bad url", "POST", "/", T + ["-H", "filename: u2", "-F", "url=not a url"]),
    ("oneshot", "POST", "/", T + ["-F", "oneshot=@one.txt"]),
    ("oneshot first", "GET", "/one.txt", T),
    ("oneshot second", "GET", "/one.txt", T),
    ("oneshot_url", "POST", "/", T + ["-F", "oneshot_url=https://example.com/o"]),
    ("oneshot_url first", "GET", "/oneshot_url", T),
    ("oneshot_url second", "GET", "/oneshot_url", T),
    ("expiring upload", "POST", "/", T + ["-H", "expire: 1s", "-F", "file=@exp.txt"]),
    ("expiring live", "GET", "/exp.txt", T),
    ("SLEEP", "", "", []),
    ("expiring gone", "GET", "/exp.txt", T),
    ("delete no token", "DELETE", "/a.txt", T),
    ("delete", "DELETE", "/a.txt", ["-H", "Authorization: del"]),
    ("delete again", "DELETE", "/a.txt", ["-H", "Authorization: del"]),
    ("get deleted", "GET", "/a.txt", T),
    ("list", "GET", "/list", T),
]

ok = 0
total = 0
times = {REF: 0.0, JAC: 0.0}
for name, method, path, args in cases:
    if name == "SLEEP":
        time.sleep(3.5)
        continue
    total += 1
    got = {}
    for host in (REF, JAC):
        flag = ["-I"] if method == "HEAD" else ["-X", method]
        t0 = time.perf_counter()
        st, ct, loc, body = curl(host, flag + args + ["http://" + host + path])
        times[host] += time.perf_counter() - t0
        got[host] = (st, ct, loc, "" if method == "HEAD" else norm(body, host) if "png" not in path else str(hash(body)))
    same = got[REF] == got[JAC]
    ok += same
    print(f"{'PASS' if same else 'DIFF'}  {name:22} ref={got[REF][:3]} jac={got[JAC][:3]}")
    if not same:
        print("      ref:", repr(got[REF][3][:120]))
        print("      jac:", repr(got[JAC][3][:120]))
print(f"\n{ok}/{total} identical")
print(f"total time ref={times[REF]*1000:.0f}ms jac={times[JAC]*1000:.0f}ms")
