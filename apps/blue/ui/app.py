from flask import Flask, jsonify, render_template_string

app = Flask(__name__)

PAGE = """<!doctype html>
<title>Fictional Bank</title>
<h1>Fictional Bank</h1>
<p>Chat UI stub. Backend API is not connected yet.</p>
"""


@app.get("/")
def index():
    return render_template_string(PAGE)


@app.get("/healthz")
def healthz():
    return jsonify(status="ok", service="ui")


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
