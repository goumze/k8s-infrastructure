"""Request parsing helpers. Every failure raises ApiError, rendered as JSON 400/404/409."""

import datetime as dt
import uuid

from flask import request


class ApiError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


def json_body():
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        raise ApiError(400, "request body must be a JSON object")
    return body


def required(body, *fields):
    missing = [f for f in fields if body.get(f) in (None, "")]
    if missing:
        raise ApiError(400, f"missing required field(s): {', '.join(missing)}")


def require_str(body, field, max_len, optional=False):
    value = body.get(field)
    if value is None or value == "":
        if optional:
            return None
        raise ApiError(400, f"{field} is required")
    if not isinstance(value, str) or len(value.strip()) > max_len:
        raise ApiError(400, f"{field} must be a string of at most {max_len} characters")
    return value.strip()


def parse_uuid(value, field):
    try:
        return str(uuid.UUID(str(value)))
    except ValueError:
        raise ApiError(400, f"{field} must be a UUID")


def parse_date(value, field):
    try:
        return dt.date.fromisoformat(value)
    except (TypeError, ValueError):
        raise ApiError(400, f"{field} must be an ISO date (YYYY-MM-DD)")


def parse_choice(value, field, choices):
    if value not in choices:
        raise ApiError(400, f"{field} must be one of {sorted(choices)}")
    return value


def query_int(name, default, minimum, maximum):
    raw = request.args.get(name, str(default))
    try:
        value = int(raw)
    except ValueError:
        raise ApiError(400, f"{name} must be an integer")
    if not minimum <= value <= maximum:
        raise ApiError(400, f"{name} must be between {minimum} and {maximum}")
    return value
