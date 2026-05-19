import os
from flask import Blueprint, send_file, send_from_directory, redirect, request, make_response

dashboard_bp = Blueprint("dashboard", __name__)

_BASE_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
_DASHBOARD_PATH = os.path.join(_BASE_DIR, "dashboard.html")
_STATIC_DIR = os.path.join(_BASE_DIR, "static")

_DASHBOARD_URL = "http://192.168.4.1/"

_NO_CACHE = {
    "Cache-Control": "no-cache, no-store, must-revalidate",
    "Pragma": "no-cache",
}


@dashboard_bp.route("/")
def index():
    return send_file(_DASHBOARD_PATH, max_age=0)


@dashboard_bp.route("/assets/<path:filename>")
def serve_static(filename):
    return send_from_directory(_STATIC_DIR, filename, max_age=3600)


# ── PWA files (must be at root path for correct scope) ──
@dashboard_bp.route("/manifest.json")
def manifest():
    return send_from_directory(
        _STATIC_DIR, "manifest.json",
        mimetype="application/manifest+json", max_age=3600,
    )


@dashboard_bp.route("/sw.js")
def service_worker():
    return send_from_directory(
        _STATIC_DIR, "sw.js",
        mimetype="application/javascript", max_age=0,
    )


# ── Captive portal detection ──

# iOS / macOS — must return HTTP 200 with non-"Success" body to trigger CNA popup
_CAPTIVE_PAGE = '''<!DOCTYPE html>
<html><head>
<meta http-equiv="refresh" content="0;url=http://192.168.4.1/">
<meta name="viewport" content="width=device-width,initial-scale=1">
</head><body style="background:#08080e;color:#e2e2ee;font-family:system-ui;
text-align:center;padding-top:40vh">
<p>Redirecting to Eye Guard...</p>
</body></html>'''


@dashboard_bp.route("/hotspot-detect.html")
@dashboard_bp.route("/library/test/success.html")
def captive_apple():
    return _CAPTIVE_PAGE, 200, {**_NO_CACHE, "Content-Type": "text/html"}


# Android — expects non-204 to trigger captive portal notification
# /generate_204 = standard Android, /generate204 = Chrome variant (no underscore)
@dashboard_bp.route("/generate_204")
@dashboard_bp.route("/generate204")
@dashboard_bp.route("/gen_204")
@dashboard_bp.route("/connectivitycheck")
@dashboard_bp.route("/connectivitycheck/gstatic/")
def captive_android():
    resp = make_response(redirect(_DASHBOARD_URL, code=302))
    resp.headers.update(_NO_CACHE)
    return resp


# Windows
@dashboard_bp.route("/connecttest.txt")
@dashboard_bp.route("/ncsi.txt")
def captive_windows():
    resp = make_response(redirect(_DASHBOARD_URL, code=302))
    resp.headers.update(_NO_CACHE)
    return resp


# Firefox
@dashboard_bp.route("/success.txt")
@dashboard_bp.route("/canonical.html")
def captive_firefox():
    resp = make_response(redirect(_DASHBOARD_URL, code=302))
    resp.headers.update(_NO_CACHE)
    return resp


# Catch-all for any unknown host (captive portal DNS redirects everything here)
@dashboard_bp.app_errorhandler(404)
def catch_all(e):
    if request.path.startswith(("/api/", "/assets/")):
        return "Not Found", 404
    return redirect(_DASHBOARD_URL)
