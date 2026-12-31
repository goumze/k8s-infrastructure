"""Shared fixtures: an embedded PostgreSQL (pgserver) with the real migration applied.

Each service module is loaded by file path (directory names contain hyphens) and its
module-level Database is pointed at the test database.
"""

import importlib.util
import pathlib
import sys

import psycopg
import pgserver
import pytest
from psycopg.conninfo import make_conninfo

CAP_ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(CAP_ROOT))

from common.db import Database  # noqa: E402

MIGRATION = CAP_ROOT / "migrations" / "0001_initial_schema.sql"
TABLES = (
    "customers, kyc_records, accounts, addresses, transactions, "
    "statement_requests, cheque_book_requests, audit_log"
)


@pytest.fixture(scope="session")
def pg_conninfo(tmp_path_factory):
    server = pgserver.get_server(tmp_path_factory.mktemp("pgdata"), cleanup_mode="stop")
    admin_uri = server.get_uri()
    with psycopg.connect(admin_uri, autocommit=True) as admin:
        admin.execute("CREATE DATABASE capability")
    conninfo = make_conninfo(admin_uri, dbname="capability")
    with psycopg.connect(conninfo, autocommit=True) as conn:
        conn.execute(MIGRATION.read_text())
    return conninfo


@pytest.fixture
def conn(pg_conninfo):
    with psycopg.connect(pg_conninfo, autocommit=True) as connection:
        connection.execute(f"TRUNCATE {TABLES} RESTART IDENTITY CASCADE")
        yield connection


def load_client(service_name, conninfo):
    """Load services/<service_name>/app.py and return a Flask test client bound to the test DB."""
    path = CAP_ROOT / service_name / "app.py"
    spec = importlib.util.spec_from_file_location(service_name.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.db = Database.from_conninfo(conninfo)
    module.app.config["TESTING"] = True
    return module.app.test_client()


@pytest.fixture
def seed(conn):
    """One customer with a current residential address, one account, and two transactions."""
    with conn.cursor() as cur:
        cur.execute("INSERT INTO customers (full_name) VALUES ('Asha Rao') RETURNING customer_id")
        customer_id = cur.fetchone()[0]
        cur.execute(
            "INSERT INTO accounts (customer_id, account_number, account_type, ledger_balance, available_balance) "
            "VALUES (%s, '100200300400', 'SAVINGS', 1500.00, 1450.00) RETURNING account_id",
            (customer_id,),
        )
        account_id = cur.fetchone()[0]
        cur.execute(
            "INSERT INTO transactions (account_id, direction, amount, balance_after, channel, description) "
            "VALUES (%s, 'CREDIT', 1000.00, 1000.00, 'NEFT', 'Opening'), "
            "(%s, 'CREDIT', 500.00, 1500.00, 'UPI', 'Salary') RETURNING transaction_id",
            (account_id, account_id),
        )
        cur.execute(
            "INSERT INTO addresses (customer_id, address_type, line1, city, state, postal_code) "
            "VALUES (%s, 'RESIDENTIAL', '12 MG Road', 'Bengaluru', 'KA', '560001') RETURNING address_id",
            (customer_id,),
        )
        address_id = cur.fetchone()[0]
    return {"customer_id": str(customer_id), "account_id": account_id, "address_id": str(address_id)}
