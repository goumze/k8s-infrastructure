import logging

from flask import Flask, jsonify, request
from werkzeug.exceptions import HTTPException

from common.db import Database
from common.validation import ApiError

log = logging.getLogger(__name__)


def actor():
    """Caller identity for the audit trail. Authentication is not yet implemented, so this comes from a header."""
    return request.headers.get("X-Actor-Id", "anonymous")[:128]


def create_service(service_name):
    app = Flask(service_name)
    db = Database.from_env()

    @app.get("/healthz")
    def healthz():
        return jsonify(status="ok", service=service_name)

    @app.errorhandler(ApiError)
    def handle_api_error(err):
        return jsonify(error=err.message), err.status

    @app.errorhandler(HTTPException)
    def handle_http_error(err):
        return jsonify(error=err.description), err.code

    @app.errorhandler(Exception)
    def handle_unexpected(err):
        log.exception("unhandled error in %s", service_name)
        return jsonify(error="internal error"), 500

    return app, db
