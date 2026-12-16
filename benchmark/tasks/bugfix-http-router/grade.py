#!/usr/bin/env python3
"""Hidden grader for the webframe routing task.

Each bug is checked by one independent test executed in a fresh interpreter
whose working directory is the candidate tree.
"""

import argparse
import json
import os
import subprocess
import sys
import time

TASK = "bugfix-http-router"

PRELUDE = r'''
import json
import os


def check(condition, message):
    if not condition:
        raise AssertionError(message)
'''

B1 = r'''
from webframe import App, Response

app = App()


@app.get("/things")
def things(request):
    return Response(body=b"ok")


response = app.handle("POST", "/things")
check(
    response.status == 405,
    "a known path with an unsupported method must be 405, got %r" % (response.status,),
)
allow = response.headers.get("allow")
check(
    allow == "GET, HEAD",
    "Allow must list the allowed methods, got %r" % (allow,),
)
missing = app.handle("GET", "/elsewhere")
check(missing.status == 404, "unknown path must be 404, got %r" % (missing.status,))
'''

B2 = r'''
from webframe import App, Response

app = App()


@app.get("/users/<user_id>/posts")
def posts(request, user_id):
    return Response(body=user_id.encode())


ok = app.handle("GET", "/users/7/posts")
check(ok.status == 200 and ok.body == b"7", "normal parameter match failed: %r" % (ok.body,))

nested = app.handle("GET", "/users/7/8/posts")
check(
    nested.status == 404,
    "a path parameter must not span '/', got status %r" % (nested.status,),
)
'''

B3 = r'''
from webframe import App, Response

app = App()


@app.get("/search")
def search(request):
    return Response(body=request.query.get("q", "").encode())


plus = app.handle("GET", "/search?q=hello+world")
check(
    plus.body == b"hello world",
    "'+' in a query must decode to a space, got %r" % (plus.body,),
)
encoded = app.handle("GET", "/search?q=a%2Bb")
check(
    encoded.body == b"a+b",
    "percent-encoded plus must decode to '+', got %r" % (encoded.body,),
)
'''

B4 = r'''
from webframe import App, Response

app = App()


@app.get("/tags")
def tags(request):
    query = request.query
    first = query.get("tag")
    every = ",".join(query.getall("tag"))
    return Response(body=("%s|%s" % (first, every)).encode())


response = app.handle("GET", "/tags?tag=a&tag=b&tag=c")
check(
    response.body == b"a|a,b,c",
    "repeated query keys must keep every value in order, got %r" % (response.body,),
)
'''

B5 = r'''
from webframe import App, Response

events = []
app = App()


@app.use
def first(request, call_next):
    events.append("first:before")
    response = call_next(request)
    events.append("first:after")
    return response


@app.use
def second(request, call_next):
    events.append("second:before")
    response = call_next(request)
    events.append("second:after")
    return response


@app.get("/ping")
def ping(request):
    events.append("handler")
    return Response(body=b"pong")


response = app.handle("GET", "/ping")
check(response.body == b"pong", "unexpected response body %r" % (response.body,))
expected = [
    "first:before",
    "second:before",
    "handler",
    "second:after",
    "first:after",
]
check(
    events == expected,
    "middleware must run in onion order, got %r" % (events,),
)
'''

B6 = r'''
from webframe import App, Response

app = App()


@app.get("/boom")
def boom(request):
    raise ZeroDivisionError("bad")


@app.errorhandler(ZeroDivisionError)
def handle_zero(request, exc):
    return Response(
        status=500,
        headers={"X-Handled": "1"},
        body=b"handled",
    )


response = app.handle("GET", "/boom")
check(
    response.status == 500,
    "an exception handler's response status must be preserved, got %r" % (response.status,),
)
check(response.body == b"handled", "handler body was not preserved: %r" % (response.body,))
check(
    response.headers.get("x-handled") == "1",
    "handler headers were not preserved: %r" % (response.headers.items(),),
)
'''

B7 = r'''
from webframe import App, Response

app = App()


@app.get("/secret")
def secret(request):
    lower = request.headers.get("x-api-key")
    upper = request.headers.get("X-API-KEY")
    return Response(body=("%s/%s" % (lower, upper)).encode())


response = app.handle("GET", "/secret", headers={"X-Api-Key": "secret"})
check(
    response.body == b"secret/secret",
    "request header lookup must be case-insensitive, got %r" % (response.body,),
)
'''

B8 = r'''
from webframe import App, Response

app = App()


@app.post("/data")
def data(request):
    value = request.json()
    return Response(body=json.dumps(value, sort_keys=True).encode())


wrong_type = app.handle(
    "POST",
    "/data",
    headers={"content-type": "text/plain"},
    body=b'{"a": 1}',
)
check(
    wrong_type.status == 415,
    "a non-JSON content type must produce 415, got %r" % (wrong_type.status,),
)

valid = app.handle(
    "POST",
    "/data",
    headers={"content-type": "application/json; charset=utf-8"},
    body=b'{"a": 1}',
)
check(valid.status == 200, "valid JSON must parse, got %r" % (valid.status,))
check(json.loads(valid.body) == {"a": 1}, "valid JSON parsed incorrectly")

invalid = app.handle(
    "POST",
    "/data",
    headers={"content-type": "application/json"},
    body=b"{not json",
)
check(
    invalid.status == 400,
    "invalid JSON must produce 400, got %r" % (invalid.status,),
)
'''

B9 = r'''
from webframe import App, Response

app = App()


@app.get("/item")
def item(request):
    return Response(
        status=200,
        headers={"X-Kind": "item"},
        body=b"payload",
    )


response = app.handle("HEAD", "/item")
check(response.status == 200, "HEAD must use the GET route, got %r" % (response.status,))
check(
    response.headers.get("x-kind") == "item",
    "HEAD must keep the response headers, got %r" % (response.headers.items(),),
)
check(
    response.body == b"",
    "a HEAD response must have an empty body, got %r" % (response.body,),
)
'''

B10 = r'''
from webframe import App, Response

app = App()


@app.get("/files/<name>")
def files(request, name):
    return Response(body=name.encode())


slash = app.handle("GET", "/files/a%2Fb")
check(slash.status == 200, "encoded slash should match one segment, got %r" % (slash.status,))
check(
    slash.body == b"a/b",
    "a path parameter must be percent-decoded, got %r" % (slash.body,),
)

space = app.handle("GET", "/files/a%20b")
check(
    space.body == b"a b",
    "percent-encoded space must decode in a path parameter, got %r" % (space.body,),
)
'''

TESTS = [
    ("B1", B1),
    ("B2", B2),
    ("B3", B3),
    ("B4", B4),
    ("B5", B5),
    ("B6", B6),
    ("B7", B7),
    ("B8", B8),
    ("B9", B9),
    ("B10", B10),
]


def clean_environ(workdir):
    env = dict(os.environ)
    env["PYTHONPATH"] = workdir
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env["PYTHONHASHSEED"] = "0"
    return env


def error_tail(stderr):
    lines = [line.strip() for line in stderr.splitlines() if line.strip()]
    if not lines:
        return ""
    return lines[-1][:600]


def run_one(bug_id, body, workdir, timeout):
    code = PRELUDE + body
    try:
        proc = subprocess.run(
            [sys.executable, "-B", "-c", code],
            cwd=workdir,
            env=clean_environ(workdir),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return False, "test timed out after %ss" % (timeout,)
    except OSError as exc:
        return False, "could not start test: %s" % (exc,)
    if proc.returncode == 0:
        return True, ""
    return False, error_tail(proc.stderr)


def grade(workdir, timeout):
    details = []
    for bug_id, body in TESTS:
        fixed, error = run_one(bug_id, body, workdir, timeout)
        details.append({"id": bug_id, "fixed": fixed, "error": error})
    fixed_count = sum(1 for item in details if item["fixed"])
    return {
        "task": TASK,
        "type": "bugfix",
        "total": len(TESTS),
        "fixed": fixed_count,
        "fix_rate": round(fixed_count / float(len(TESTS)), 4),
        "details": details,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description="Grade the webframe bugfix task.")
    parser.add_argument("--workdir", required=True)
    parser.add_argument("--baseline-workdir", default=None)
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--json", action="store_true", dest="as_json")
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args(argv)

    workdir = os.path.abspath(args.workdir)
    if not os.path.isdir(workdir):
        print("error: workdir is not a directory: %s" % (workdir,), file=sys.stderr)
        return 2

    started = time.time()
    payload = grade(workdir, args.timeout)
    payload["duration_seconds"] = round(time.time() - started, 2)

    if args.as_json:
        print(json.dumps(payload, sort_keys=True))
    else:
        print("%s: %s/%s fixed" % (payload["task"], payload["fixed"], payload["total"]))
        for item in payload["details"]:
            print("  %s %s %s" % (item["id"], "PASS" if item["fixed"] else "FAIL", item["error"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
