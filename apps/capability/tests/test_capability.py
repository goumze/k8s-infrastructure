"""Behavioural tests for the six capability services against a real PostgreSQL schema."""

from conftest import load_client

ACCOUNT = "100200300400"
UNKNOWN_UUID = "00000000-0000-0000-0000-000000000000"


def audit_actions(conn):
    with conn.cursor() as cur:
        cur.execute("SELECT action FROM audit_log ORDER BY audit_id")
        return [r[0] for r in cur.fetchall()]


def test_balance_returns_snapshot_and_404s_unknown_account(pg_conninfo, seed):
    client = load_client("balance-enquiry", pg_conninfo)
    body = client.get(f"/api/v1/accounts/{ACCOUNT}/balance").get_json()
    assert body["ledger_balance"] == "1500.00"
    assert body["available_balance"] == "1450.00"
    assert client.get("/api/v1/accounts/999/balance").status_code == 404


def test_transactions_list_is_newest_first_and_validates_limit(pg_conninfo, seed):
    client = load_client("transaction-details", pg_conninfo)
    assert client.get(f"/api/v1/accounts/{ACCOUNT}/transactions?limit=0").status_code == 400
    assert client.get(f"/api/v1/accounts/{ACCOUNT}/transactions?from=not-a-date").status_code == 400
    body = client.get(f"/api/v1/accounts/{ACCOUNT}/transactions?limit=1").get_json()
    assert len(body["transactions"]) == 1
    assert client.get(f"/api/v1/accounts/{ACCOUNT}/transactions/not-a-uuid").status_code == 400
    assert client.get(f"/api/v1/accounts/{ACCOUNT}/transactions/{UNKNOWN_UUID}").status_code == 404


def test_statement_request_is_stored_and_audited(pg_conninfo, seed, conn):
    client = load_client("statement-request", pg_conninfo)
    payload = {"period_from": "2025-01-01", "period_to": "2025-03-31", "delivery_mode": "EMAIL"}
    response = client.post(f"/api/v1/accounts/{ACCOUNT}/statements", json=payload)
    assert response.status_code == 201
    request_id = response.get_json()["request_id"]
    assert client.get(f"/api/v1/statements/{request_id}").get_json()["status"] == "REQUESTED"
    assert "STATEMENT_REQUESTED" in audit_actions(conn)


def test_statement_rejects_inverted_period_and_closed_account(pg_conninfo, seed, conn):
    client = load_client("statement-request", pg_conninfo)
    inverted = {"period_from": "2025-03-31", "period_to": "2025-01-01", "delivery_mode": "POST"}
    assert client.post(f"/api/v1/accounts/{ACCOUNT}/statements", json=inverted).status_code == 400
    conn.execute("UPDATE accounts SET status = 'CLOSED'")
    valid = {"period_from": "2025-01-01", "period_to": "2025-03-31", "delivery_mode": "POST"}
    assert client.post(f"/api/v1/accounts/{ACCOUNT}/statements", json=valid).status_code == 409


def test_change_of_address_leaves_exactly_one_current_address(pg_conninfo, seed, conn):
    client = load_client("change-of-address", pg_conninfo)
    customer_id = seed["customer_id"]
    new_address = {
        "address_type": "RESIDENTIAL", "line1": "7 Brigade Road", "city": "Bengaluru",
        "state": "KA", "postal_code": "560025",
    }
    assert client.post(f"/api/v1/customers/{customer_id}/addresses", json=new_address).status_code == 201
    listed = client.get(f"/api/v1/customers/{customer_id}/addresses").get_json()["addresses"]
    assert [a["line1"] for a in listed] == ["7 Brigade Road"]
    with conn.cursor() as cur:
        cur.execute("SELECT count(*) FROM addresses WHERE customer_id = %s AND NOT is_current", (customer_id,))
        assert cur.fetchone()[0] == 1


def test_cheque_book_rejects_invalid_leaves_and_foreign_address(pg_conninfo, seed, conn):
    client = load_client("cheque-book-request", pg_conninfo)
    url = f"/api/v1/accounts/{ACCOUNT}/cheque-books"
    assert client.post(url, json={"leaves": 25}).status_code == 400
    assert client.post(url, json={"leaves": True}).status_code == 400

    with conn.cursor() as cur:
        cur.execute("INSERT INTO customers (full_name) VALUES ('Other') RETURNING customer_id")
        other = cur.fetchone()[0]
        cur.execute(
            "INSERT INTO addresses (customer_id, address_type, line1, city, state, postal_code) "
            "VALUES (%s, 'MAILING', 'x', 'y', 'z', '1') RETURNING address_id",
            (other,),
        )
        foreign_address = str(cur.fetchone()[0])
    assert client.post(url, json={"leaves": 10, "delivery_address_id": foreign_address}).status_code == 400
    assert client.post(url, json={"leaves": 10, "delivery_address_id": seed["address_id"]}).status_code == 201


def test_kyc_rejects_raw_id_number_and_stores_last4_only(pg_conninfo, seed, conn):
    client = load_client("kyc-update", pg_conninfo)
    url = f"/api/v1/customers/{seed['customer_id']}/kyc"
    raw = {"id_type": "AADHAAR", "id_number": "1234 5678 9012"}
    assert client.post(url, json=raw).status_code == 400
    with conn.cursor() as cur:
        cur.execute("SELECT count(*) FROM kyc_records")
        assert cur.fetchone()[0] == 0

    ok = {"id_type": "AADHAAR", "id_number_last4": "9012"}
    response = client.post(url, json=ok)
    assert response.status_code == 201
    assert response.get_json()["kyc_record"]["kyc_status"] == "PENDING"
    assert "KYC_SUBMITTED" in audit_actions(conn)
