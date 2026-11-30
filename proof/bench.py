import subprocess, time
for host in ["localhost:8701", "localhost:8702"]:
    t = time.perf_counter()
    for i in range(100):
        subprocess.run(["curl", "-s", "-o", "/dev/null", "-H", "Authorization: tok", "-H", f"filename: b{i}.txt", "-H", "expire: 2s", "-F", "file=@fx/a.txt", f"http://{host}/"])
    up = (time.perf_counter() - t) * 10
    t = time.perf_counter()
    for i in range(100):
        subprocess.run(["curl", "-s", "-o", "/dev/null", f"http://{host}/b{i}.txt"])
    get = (time.perf_counter() - t) * 10
    print(f"{host}: upload {up:.1f} ms/req, get {get:.1f} ms/req")
