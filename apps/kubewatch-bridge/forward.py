#!/usr/bin/env python3
import json
import os
import sys
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

GOTIFY_URL = os.environ.get("GOTIFY_URL", "http://gotify.monitoring.svc.cluster.local/message")
TOKEN_FILE = os.environ.get("GOTIFY_TOKEN_FILE", "/tokens/kubewatch")
CLUSTER_NAME = os.environ.get("CLUSTER_NAME", "")
PORT = int(os.environ.get("PORT", "8080"))

ERROR_REASONS = {
    "BackOff",
    "CrashLoopBackOff",
    "ErrImagePull",
    "Evicted",
    "Failed",
    "FailedAttachVolume",
    "FailedCreate",
    "FailedCreatePodSandBox",
    "FailedMount",
    "FailedScheduling",
    "ImagePullBackOff",
    "NodeNotReady",
    "OOMKilled",
    "OOMKilling",
}
PRIORITIES = {"warning": 5, "error": 8}


def read_token():
    try:
        with open(TOKEN_FILE, encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return ""


def parse_event(payload):
    data = payload.get("data") or {}
    obj = data.get("obj") or {}
    involved = obj.get("involvedObject") or obj.get("regarding") or {}
    meta = obj.get("metadata") or {}
    return {
        "operation": data.get("operation", ""),
        "type": obj.get("type", ""),
        "reason": obj.get("reason", ""),
        "message": obj.get("message") or obj.get("note") or "",
        "kind": involved.get("kind", ""),
        "namespace": involved.get("namespace") or meta.get("namespace", ""),
        "name": involved.get("name") or meta.get("name", ""),
    }


def is_notifiable(event):
    if event["operation"] != "create":
        return False
    if event["type"].lower() in ("warning", "error"):
        return True
    return event["reason"] == "Evicted"


def severity(event):
    if event["type"].lower() == "error" or event["reason"] in ERROR_REASONS:
        return "error"
    return "warning"


def send(event):
    token = read_token()
    if not token:
        raise RuntimeError(f"gotify token missing from {TOKEN_FILE}")
    level = severity(event)
    target = f"{event['namespace']}/{event['name']}" if event["namespace"] else event["name"]
    title = f"{level.capitalize()}: {event['reason']}: {target}"
    if CLUSTER_NAME:
        title = f"[{CLUSTER_NAME}] {title}"
    message = f"{event['kind']} {target}\n{event['message']}"
    body = json.dumps({"title": title, "message": message, "priority": PRIORITIES[level]}).encode()
    request = urllib.request.Request(
        GOTIFY_URL,
        data=body,
        headers={"Content-Type": "application/json", "X-Gotify-Key": token},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        if response.status >= 300:
            raise RuntimeError(f"gotify returned {response.status}")


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length)
        try:
            event = parse_event(json.loads(raw))
            if is_notifiable(event):
                send(event)
            self.send_response(204)
        except Exception as exc:
            self.log_message("forward failed: %s", exc)
            self.send_response(502)
        self.end_headers()

    def log_message(self, fmt, *args):
        sys.stderr.write(f"{fmt % args}\n")
        sys.stderr.flush()


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
