from flask import Flask, jsonify, request

app = Flask(__name__)


@app.get("/healthz")
def healthz():
    return jsonify(status="ok", service="pii-redaction")


@app.post("/api/v1/redact")
def redact():
    payload = request.get_json(silent=True) or {}
    text = payload.get("text", "")
    # Stub: returns the text unchanged. Real redaction masks PII before LLM calls.
    return jsonify(redacted_text=text, redactions=[])


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
