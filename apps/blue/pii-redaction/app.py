from flask import Flask, jsonify, request

app = Flask(__name__)


@app.get("/healthz")
def healthz():
    return jsonify(status="ok", service="pii-redaction")


@app.post("/api/v1/redact")
def redact():
    payload = request.get_json(silent=True) or {}
    # Stub: returns the input unchanged. Real redaction calls the Bedrock Guardrail.
    return jsonify(redacted_text=payload.get("text", ""), redactions=[])


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
