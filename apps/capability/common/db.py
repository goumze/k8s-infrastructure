"""RDS PostgreSQL access. Credentials come from the Secrets Manager secret named by DB_SECRET_ARN.

The pool is opened lazily on first use so that the module can be imported without a database.
"""

import json
import os
import threading
from contextlib import contextmanager

import boto3
from psycopg.conninfo import make_conninfo
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from psycopg_pool import ConnectionPool


def _read_secret(secret_arn):
    client = boto3.client("secretsmanager", region_name=os.environ.get("AWS_REGION"))
    return json.loads(client.get_secret_value(SecretId=secret_arn)["SecretString"])


def _conninfo_from_env():
    secret = _read_secret(os.environ["DB_SECRET_ARN"])
    return make_conninfo(
        host=os.environ["DB_HOST"],
        port=os.environ.get("DB_PORT", "5432"),
        dbname=os.environ.get("DB_NAME", "capability"),
        user=secret["username"],
        password=secret["password"],
        sslmode="require",
    )


class Database:
    def __init__(self, conninfo_factory):
        self._conninfo_factory = conninfo_factory
        self._pool = None
        self._lock = threading.Lock()

    @classmethod
    def from_env(cls):
        return cls(_conninfo_from_env)

    @classmethod
    def from_conninfo(cls, conninfo):
        return cls(lambda: conninfo)

    def _get_pool(self):
        if self._pool is None:
            with self._lock:
                if self._pool is None:
                    self._pool = ConnectionPool(
                        self._conninfo_factory(),
                        min_size=1,
                        max_size=int(os.environ.get("DB_POOL_MAX", "5")),
                        open=True,
                    )
        return self._pool

    @contextmanager
    def transaction(self):
        """Yield a cursor inside one transaction: commit on success, roll back on any exception."""
        with self._get_pool().connection() as conn:
            with conn.transaction():
                with conn.cursor(row_factory=dict_row) as cur:
                    yield cur


def record_audit(cur, actor, action, entity_type, entity_id, details=None):
    cur.execute(
        "INSERT INTO audit_log (actor, action, entity_type, entity_id, details) "
        "VALUES (%s, %s, %s, %s, %s)",
        (actor, action, entity_type, entity_id, Jsonb(details or {})),
    )
