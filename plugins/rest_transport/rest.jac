import json;
import threading;
import time;
import http.server;
import http.client;
import urllib.parse;
import base64;
import email.parser;
import email.policy;
import from transport.contract { Transport, Request, Response, Claim, Tick, CannotListen }
import from common.contract { Host }

obj Route {
    has method: str,
        parts: list[str],
        target: str,
        args: list[str];
}

obj HttpClaim(Claim) {
    has srv: any = None;
}

glob served: dict[str, any] = {"work": []};

class Handler(http.server.BaseHTTPRequestHandler) {
    def do_GET;

    def do_POST;

    def do_PUT;

    def do_DELETE;

    def do_HEAD;

    def log_message(format: str, *args: any);
}

obj RestTransport(Transport) {
    has routes: list[str] = [];

    def open(host: dyn Host);

    def send(address: str, r: Request, seconds: float) -> Response;

    def claim(address: str) -> Claim;

    def listen(
        claim: Claim,
        handle: Callable[[Request], Response],
        ticks: list[Tick],
        listening: Callable[[int], None] | None,
    );

    def on_loop(work: Callable[[], None]);

    def serving -> bool;

    def serves_paths -> bool;
}

def parse_route(spec: str) -> Route;

def route_args(r: Route, method: str, parts: list[str]) -> dict[str, str] | None;

def body_of(ctype: str, raw: bytes) -> any;

def fail(status: int, text: str, desc: str) -> Response;

def reply(status: int, ctype: str, body: bytes) -> Response;

def credentials(headers: dict[str, str], query: str) -> dict[str, str];

def arg_value(spec: str, vals: dict[str, any], headers: dict[str, str]) -> tuple[str, str];

def answer(h: any);

def multipart(ctype: str, raw: bytes) -> list[dict[str, any]];

def call_route(r: Route, vals: dict[str, any], headers: dict[str, str], client: str) -> Response;

def keep_file(data: bytes, ctype: str, target: str, client: str) -> dict[str, any];

def call_jac(method: str, path: str, query: str, body: bytes, client: str) -> any;

def unwrap(resp: Response) -> Response;

def write(h: any, resp: Response);
