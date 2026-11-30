import os;
import re;
import time;
import json;
import datetime;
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

glob plain: str = "text/plain; charset=utf-8",
     landing: str = open(
         os.path.join(os.path.dirname(os.path.abspath(__file__)), "landing.txt")
     ).read(),
     auth_tokens: list[str] = [t for t in os.environ.get("RP_AUTH_TOKENS", "").split(",") if t],
     delete_tokens: list[str] = [t for t in os.environ.get("RP_DELETE_TOKENS", "").split(",") if t],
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
def humantime(s: str) -> int;
def mime_of(name: str) -> str;

def:pub index -> Reply;
def:pub version(auth: str) -> Reply;
def:pub listing(auth: str) -> Reply;
@limit(uses=300, per=60.0)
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
