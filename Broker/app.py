"""WSGI token exchange for one registered GhostSound client. Terminate TLS upstream."""
import json
import os
from urllib import error, parse, request
from wsgiref.simple_server import make_server

TOKEN_URL = "https://secure.soundcloud.com/oauth/token"
REDIRECT_URI = "ghostsound://oauth/callback"


def token_form(payload, client_id, secret):
    if not isinstance(payload, dict):
        raise ValueError("Invalid request")
    grant = payload.get("grant_type")
    if grant == "authorization_code":
        fields = ("code", "code_verifier")
    elif grant == "refresh_token":
        fields = ("refresh_token",)
    else:
        raise ValueError("Unsupported grant")
    if set(payload) != {"grant_type", *fields}:
        raise ValueError("Unexpected fields")
    if any(not isinstance(payload.get(key), str) or not payload[key] for key in fields):
        raise ValueError("Missing grant data")
    form = {**payload, "client_id": client_id, "client_secret": secret}
    if grant == "authorization_code":
        form["redirect_uri"] = REDIRECT_URI
    return parse.urlencode(form).encode()


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def application(env, respond):
    def reply(status, body):
        data = json.dumps(body).encode()
        respond(status, [("Content-Type", "application/json"), ("Cache-Control", "no-store"),
                         ("Content-Length", str(len(data)))])
        return [data]

    if env.get("PATH_INFO") != "/token" or env.get("REQUEST_METHOD") != "POST":
        return reply("404 Not Found", {"error": "not_found"})
    try:
        size = int(env.get("CONTENT_LENGTH") or "0")
        if not 0 < size <= 16384:
            raise ValueError()
        payload = json.loads(env["wsgi.input"].read(size))
        body = token_form(payload, os.environ["SC_CLIENT_ID"], os.environ["SC_CLIENT_SECRET"])
    except (ValueError, UnicodeError):
        return reply("400 Bad Request", {"error": "invalid_request"})
    except KeyError:
        return reply("503 Service Unavailable", {"error": "not_configured"})
    req = request.Request(TOKEN_URL, data=body, headers={"Accept": "application/json",
                          "Content-Type": "application/x-www-form-urlencoded"})
    try:
        with request.build_opener(NoRedirect()).open(req, timeout=15) as result:
            obj = json.load(result)
            tokens = {k: obj[k] for k in ("access_token", "refresh_token", "expires_in")}
            return reply("200 OK", tokens)
    except error.HTTPError as exc:
        return reply("429 Too Many Requests" if exc.code == 429 else "400 Bad Request",
                     {"error": "exchange_declined"})
    except (OSError, ValueError, KeyError):
        return reply("502 Bad Gateway", {"error": "upstream_unavailable"})


if __name__ == "__main__":
    with make_server("127.0.0.1", 8765, application) as server:
        server.serve_forever()
