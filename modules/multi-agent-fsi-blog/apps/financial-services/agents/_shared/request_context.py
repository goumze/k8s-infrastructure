"""Per-request ID so one user request can be followed across pods in the logs.

The Flask API mints the ID (or accepts an incoming X-Request-ID), each FastAPI
server binds it from the header via request_id_middleware, and the A2A and MCP
clients forward it with current_headers(). Every log line carries it.
"""
from __future__ import annotations

import logging
import os
import uuid
from contextvars import ContextVar

REQUEST_ID_HEADER = "X-Request-ID"
request_id_var: ContextVar[str] = ContextVar("request_id", default="-")


class _RequestIdFilter(logging.Filter):
    def filter(self, record: logging.LogRecord) -> bool:
        record.request_id = request_id_var.get()
        return True


def configure_logging() -> None:
    handler = logging.StreamHandler()
    handler.addFilter(_RequestIdFilter())
    handler.setFormatter(
        logging.Formatter("%(asctime)s %(levelname)s %(name)s [%(request_id)s]: %(message)s")
    )
    logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"), handlers=[handler])


def current_headers() -> dict[str, str]:
    request_id = request_id_var.get()
    return {REQUEST_ID_HEADER: request_id} if request_id != "-" else {}


async def request_id_middleware(request, call_next):
    request_id_var.set(request.headers.get(REQUEST_ID_HEADER) or uuid.uuid4().hex)
    return await call_next(request)
