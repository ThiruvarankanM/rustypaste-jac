import os;
import re;
import time;
import json;
import datetime;
import mimetypes;
import posixpath;
import urllib.parse;
import threading;
import from stdjac { remove, sweep }

node Paste {
    has name: str,
        kind: str,
        file: File | None = None,
        url: str = "",
        expires_ms: int = 0,
        created: float = 0.0;
}

obj Served {
    has status: int = 200,
        body: str = "",
        ctype: str = "",
        location: str = "",
        file_id: str = "";
}

obj Reply {
    has status: int,
        body: str,
        ctype: str;
}

glob guard: threading.Lock = threading.Lock();

glob plain: str = "text/plain; charset=utf-8",
     landing: str = open(
         os.path.join(os.path.dirname(os.path.abspath(__file__)), "landing.txt")
     ).read(),
     auth_tokens: list[str] = [t for t in os.environ.get("RP_AUTH_TOKENS", "").split(",") if t],
     delete_tokens: list[str] = [t for t in os.environ.get("RP_DELETE_TOKENS", "").split(",") if t],
     magic: list[tuple[bytes, int, str, str]] = [
         (b"\x89PNG\r\n\x1a\n", 0, "image/png", "png"),
         (b"\xff\xd8\xff", 0, "image/jpeg", "jpg"),
         (b"GIF8", 0, "image/gif", "gif"),
         (b"WEBP", 8, "image/webp", "webp"),
         (b"%PDF", 0, "application/pdf", "pdf"),
         (b"PK\x03\x04", 0, "application/zip", "zip"),
         (b"\x1f\x8b", 0, "application/gzip", "gz"),
         (b"\x7fELF", 0, "application/x-executable", "elf"),
         (b"MZ", 0, "application/vnd.microsoft.portable-executable", "exe"),
         (b"WAVE", 8, "audio/x-wav", "wav"),
         (b"ID3", 0, "audio/mpeg", "mp3"),
         (b"OggS", 0, "audio/ogg", "ogg"),
         (b"fLaC", 0, "audio/x-flac", "flac"),
         (b"\x1aE\xdf\xa3", 0, "video/x-matroska", "mkv"),
     ],
     units: dict[str, float] = {
         "nanos": 1e-9, "nsec": 1e-9, "ns": 1e-9,
         "usec": 1e-6, "us": 1e-6, "µs": 1e-6,
         "millis": 0.001, "msec": 0.001, "ms": 0.001,
         "seconds": 1.0, "second": 1.0, "secs": 1.0, "sec": 1.0, "s": 1.0,
         "minutes": 60.0, "minute": 60.0, "mins": 60.0, "min": 60.0, "m": 60.0,
         "hours": 3600.0, "hour": 3600.0, "hrs": 3600.0, "hr": 3600.0, "h": 3600.0,
         "days": 86400.0, "day": 86400.0, "d": 86400.0,
         "weeks": 604800.0, "week": 604800.0, "wks": 604800.0, "wk": 604800.0, "w": 604800.0,
         "months": 2630016.0, "month": 2630016.0, "M": 2630016.0,
         "years": 31557600.0, "year": 31557600.0, "y": 31557600.0,
     },
     blacklist: list[str] = [
         "application/x-dosexec",
         "application/java-archive",
         "application/java-vm",
         "audio/",
     ],
     overrides: list[tuple[str, str]] = [
         ("image/jpeg", r"^.*\.jpg$"),
         ("image/png", r"^.*\.png$"),
         ("image/svg+xml", r"^.*\.svg$"),
         ("video/webm", r"^.*\.webm$"),
         ("video/x-matroska", r"^.*\.mkv$"),
         ("application/octet-stream", r"^.*\.bin$"),
         ("text/plain", r"^.*\.(log|txt|diff|sh|rs|toml)$"),
     ];

def say(status: int, body: str) -> Reply;
def allowed(auth: str, tokens: list[str]) -> bool;
def live -> list[Paste];
def find(name: str) -> Paste | None;
def humantime(s: str) -> tuple[int, str];
def sniff(data: bytes) -> tuple[str, str];
def extension(name: str) -> str;
def text_like(m: str) -> bool;
def mime_of(name: str) -> str;

def:pub index -> Reply;
def:pub version(auth: str) -> Reply;
def:pub listing(auth: str) -> Reply;
@limit(uses=300, per=60.0)
@accepts(most=10000000)
def:pub upload(
    kind: str,
    name: str,
    file: File | None,
    text: str,
    expire: str,
    filename: str,
    auth: str,
    host: str,
) -> Reply;
def:pub serve(file: str, query: str, auth: str) -> Served;
def:pub drop(file: str, auth: str) -> Reply;

@schedule(interval=2.0)
def expire_old;
