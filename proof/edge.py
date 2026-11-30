import hashlib, json, os, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

def fixtures():
    os.makedirs("edge", exist_ok=True)
    def w(n, b):
        open(os.path.join("edge", n), "wb").write(b)
    w("big5m.bin", os.urandom(5 * 1024 * 1024))
    w("big11m.bin", os.urandom(11 * 1024 * 1024))
    w("héllo wörld.txt", b"unicode\n")
    w("日本語.txt", b"cjk\n")
    w("x;y=z.txt", b"odd\n")
    w(".hidden", b"hidden\n")
    w("a" * 200 + ".txt", b"long\n")
    w("noext_text", b"plain text here\n")
    w("noext_png", b"\x89PNG\r\n\x1a\n" + b"\0" * 100)
    w("noext_pdf", b"%PDF-1.4\n%xx\n")
    w("prog.exe", b"MZ" + b"\0" * 200)
    w("noext_exe", b"MZ" + b"\0" * 200)
    w("song.wav", b"RIFF\x24\0\0\0WAVEfmt " + b"\0" * 100)
    w("song.txt", b"RIFF\x24\0\0\0WAVEfmt " + b"\0" * 100)
    w("data.json", b'{"a":1}\n')
    w("page.html", b"<html><body>hi</body></html>\n")
    w("img.jpg", b"\xff\xd8\xff\xe0" + b"\0" * 100)
    w("a.txt", b"a\n")
    w("b.txt", b"b\n")
    for i in range(40):
        w(f"c{i}.txt", f"c{i}\n".encode())
    w("race.txt", b"race\n")

os.chdir(os.path.dirname(os.path.abspath(__file__)))
fixtures()

REF, JAC = "localhost:8701", "localhost:8702"
T = ["-H", "Authorization: tok"]

def curl(host, args):
    out = subprocess.run(["curl", "-s", "-g", "-D", "-", "-o", "-", *args], capture_output=True, cwd="edge").stdout
    head, _, body = out.partition(b"\r\n\r\n")
    while head.startswith(b"HTTP/1.1 100"):
        head, _, body = body.partition(b"\r\n\r\n")
    lines = head.decode("latin-1").split("\r\n")
    status = int(lines[0].split()[1]) if lines[0] else 0
    hdr = {l.split(":", 1)[0].lower(): l.split(":", 1)[1].strip() for l in lines[1:] if ":" in l}
    return status, hdr.get("content-type", ""), hdr.get("location", "").replace(host, "HOST"), body

def norm(b, host):
    if len(b) > 2000:
        return "sha:" + hashlib.sha256(b).hexdigest()[:16]
    s = b.decode("utf-8", "replace").replace(host, "HOST")
    s = re.sub(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d", "DATE", s)
    if s.startswith("[{"):
        s = json.dumps(sorted(json.loads(s), key=lambda x: x["file_name"]))
    return s

def up(field, file, *extra):
    return ("POST", "/", T + list(extra) + ["-F", f"{field}=@{file}"])

cases = [
    ("huge 5MB upload", *up("file", "big5m.bin")),
    ("huge 5MB download", "GET", "/big5m.bin", T),
    ("huge 11MB > max_content_length", *up("file", "big11m.bin")),
    ("huge 11MB not stored", "GET", "/big11m.bin", T),
    ("unicode name", *up("file", "héllo wörld.txt")),
    ("unicode get raw", "GET", "/héllo_wörld.txt", T),
    ("unicode get encoded", "GET", "/h%C3%A9llo_w%C3%B6rld.txt", T),
    ("cjk name", *up("file", "日本語.txt")),
    ("cjk get encoded", "GET", "/%E6%97%A5%E6%9C%AC%E8%AA%9E.txt", T),
    ("semicolon/equals name", *up("file", '"x;y=z.txt"')),
    ("dotfile name", *up("file", ".hidden")),
    ("dotfile get", "GET", "/.hidden", T),
    ("200-char name", *up("file", "a" * 200 + ".txt")),
    ("filename header traversal", *up("file", "a.txt", "-H", "filename: ../../etc/evil.txt")),
    ("traversal get", "GET", "/..%2F..%2Fetc%2Fevil.txt", T),
    ("filename header with space", *up("file", "b.txt", "-H", "filename: my notes.txt")),
    ("filename header unicode", *up("file", "b.txt", "-H", "filename: café.txt")),
    ("filename header empty", *up("file", "b.txt", "-H", "filename: ")),
    ("expire garbage", *up("file", "a.txt", "-H", "expire: abc")),
    ("expire zero", *up("file", "a.txt", "-H", "filename: z0.txt", "-H", "expire: 0s")),
    ("expire negative", *up("file", "a.txt", "-H", "filename: zn.txt", "-H", "expire: -5s")),
    ("expire with space", *up("file", "a.txt", "-H", "filename: zs.txt", "-H", "expire: 1 h")),
    ("expire compound", *up("file", "a.txt", "-H", "filename: zc.txt", "-H", "expire: 1h 30min")),
    ("expire unknown unit", *up("file", "a.txt", "-H", "filename: zu.txt", "-H", "expire: 5 fortnights")),
    ("expire years", *up("file", "a.txt", "-H", "filename: zy.txt", "-H", "expire: 2years")),
    ("expire empty", *up("file", "a.txt", "-H", "filename: ze.txt", "-H", "expire: ")),
    ("no-ext text", *up("file", "noext_text")),
    ("no-ext png", *up("file", "noext_png")),
    ("no-ext pdf", *up("file", "noext_pdf")),
    ("png ctype on get", "GET", "/noext_png.png", T),
    ("json ctype on get", "GET", "/data.json", T),
    ("json upload", *up("file", "data.json")),
    ("json get", "GET", "/data.json", T),
    ("html upload", *up("file", "page.html")),
    ("html get ctype", "GET", "/page.html", T),
    ("jpg upload", *up("file", "img.jpg")),
    ("jpg get ctype", "GET", "/img.jpg", T),
    ("blacklist exe by name", *up("file", "prog.exe")),
    ("blacklist exe by content", *up("file", "noext_exe")),
    ("blacklist wav by name", *up("file", "song.wav")),
    ("blacklist wav disguised .txt", *up("file", "song.txt")),
    ("two files one request", "POST", "/", T + ["-F", "file=@c0.txt", "-F", "file=@c1.txt"]),
    ("url + file one request", "POST", "/", T + ["-F", "file=@c2.txt", "-F", "url=https://example.com"]),
    ("url ftp scheme", "POST", "/", T + ["-H", "filename: ftp", "-F", "url=ftp://example.com/f"]),
    ("url javascript scheme", "POST", "/", T + ["-H", "filename: js", "-F", "url=javascript:alert(1)"]),
    ("auth bearer prefix", "GET", "/version", ["-H", "Authorization: Bearer tok"]),
    ("auth extra words", "GET", "/version", ["-H", "Authorization: one two tok"]),
    ("auth wrong", "GET", "/version", ["-H", "Authorization: nope"]),
    ("auth empty", "GET", "/version", ["-H", "Authorization:"]),
    ("delete with upload token", "DELETE", "/c0.txt", T),
    ("delete missing with bad token", "DELETE", "/zzz.txt", ["-H", "Authorization: nope"]),
    ("head missing", "HEAD", "/zzz.txt", T),
    ("post no body", "POST", "/", T),
    ("post raw text not multipart", "POST", "/", T + ["-H", "Content-Type: text/plain", "--data-binary", "hello"]),
    ("put not allowed", "PUT", "/", T),
    ("get nested path", "GET", "/a/b.txt", T),
]

def run(host, method, path, args):
    flag = ["-I"] if method == "HEAD" else ["-X", method]
    return curl(host, flag + args + ["http://" + host + path])

ok = total = 0
rows = []
for name, method, path, args in cases:
    total += 1
    got = {}
    for host in (REF, JAC):
        st, ct, loc, body = run(host, method, path, args)
        got[host] = (st, ct, loc, "" if method == "HEAD" else norm(body, host))
    same = got[REF] == got[JAC]
    ok += same
    print(f"{'PASS' if same else 'DIFF'}  {name:34} ref={got[REF][:2]} jac={got[JAC][:2]}")
    if not same:
        print("      ref:", repr(got[REF][2:])[:160])
        print("      jac:", repr(got[JAC][2:])[:160])

def burst(host, jobs):
    with ThreadPoolExecutor(20) as ex:
        return list(ex.map(lambda a: run(host, "POST", "/", T + a), jobs))

print("\n-- concurrency --")
for host in (REF, JAC):
    t0 = time.perf_counter()
    res = burst(host, [["-F", f"file=@c{i}.txt"] for i in range(3, 40)])
    dt = (time.perf_counter() - t0) * 1000
    codes = sorted(set(r[0] for r in res))
    race = burst(host, [["-H", "filename: race.txt", "-F", "file=@race.txt"]] * 20)
    wins = sum(r[0] == 200 for r in race)
    lst = json.loads(run(host, "GET", "/list", T)[3])
    cs = sum(1 for x in lst if re.match(r"c\d+\.txt", x["file_name"]))
    print(f"{host}: 37 parallel uploads -> codes {codes}, {cs} c*.txt listed, {dt:.0f} ms | 20 racing same name -> {wins} won")

print(f"\n{ok}/{total} identical")
