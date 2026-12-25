from flask import Flask, jsonify, request

app = Flask(__name__)


@app.get("/healthz")
def healthz():
    return jsonify(status="ok", service="authorisation")


@app.post("/api/v1/authorise")
def authorise():
    payload = request.get_json(silent=True) or {}
    # Stub: allows every request. Real checks map the user's role to permitted tools.
    return jsonify(
        allowed=True,
        user=payload.get("user_id"),
        action=payload.get("action"),
    )


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
