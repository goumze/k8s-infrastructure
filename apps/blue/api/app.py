from flask import Flask, jsonify, request

app = Flask(__name__)


@app.get("/healthz")
def healthz():
    return jsonify(status="ok", service="api")


@app.post("/api/v1/requests")
def create_request():
    payload = request.get_json(silent=True) or {}
    # Stub: a real implementation forwards the request to the coordinator agent.
    return jsonify(
        status="accepted",
        request_id="stub-request-id",
        received=payload,
    ), 202


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
