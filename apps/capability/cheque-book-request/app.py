"""Cheque Book Request capability: order a cheque book for an account and report its status."""

from flask import jsonify

from common.db import record_audit
from common.lookups import account_by_number
from common.service import actor, create_service
from common.validation import ApiError, json_body, parse_uuid

app, db = create_service("cheque-book-request")

LEAF_OPTIONS = (10, 20, 50)
BLOCKED_ACCOUNT_STATUSES = {"FROZEN", "CLOSED"}


@app.post("/api/v1/accounts/<account_number>/cheque-books")
def request_cheque_book(account_number):
    body = json_body()
    leaves = body.get("leaves")
    if type(leaves) is not int or leaves not in LEAF_OPTIONS:
        raise ApiError(400, f"leaves must be one of {list(LEAF_OPTIONS)}")
    address_id = body.get("delivery_address_id")
    if address_id is not None:
        address_id = parse_uuid(address_id, "delivery_address_id")

    with db.transaction() as cur:
        account = account_by_number(cur, account_number)
        if account["status"] in BLOCKED_ACCOUNT_STATUSES:
            raise ApiError(409, f"account is {account['status'].lower()}")
        if address_id is not None:
            cur.execute(
                "SELECT 1 FROM addresses a JOIN accounts acc ON acc.customer_id = a.customer_id "
                "WHERE a.address_id = %s AND acc.account_id = %s",
                (address_id, account["account_id"]),
            )
            if cur.fetchone() is None:
                raise ApiError(400, "delivery_address_id does not belong to this account's customer")
        cur.execute(
            "INSERT INTO cheque_book_requests (account_id, leaves, delivery_address_id) "
            "VALUES (%s, %s, %s) RETURNING request_id, status, requested_at",
            (account["account_id"], leaves, address_id),
        )
        row = cur.fetchone()
        record_audit(
            cur, actor(), "CHEQUE_BOOK_REQUESTED", "cheque_book_request", row["request_id"],
            {"account_number": account_number, "leaves": leaves},
        )
    return jsonify(
        request_id=str(row["request_id"]),
        status=row["status"],
        requested_at=row["requested_at"].isoformat(),
    ), 201


@app.get("/api/v1/cheque-books/<request_id>")
def get_cheque_book_request(request_id):
    request_id = parse_uuid(request_id, "request_id")
    with db.transaction() as cur:
        cur.execute(
            "SELECT c.request_id, c.leaves, c.status, c.requested_at, c.dispatched_at, "
            "a.account_number FROM cheque_book_requests c JOIN accounts a ON a.account_id = c.account_id "
            "WHERE c.request_id = %s",
            (request_id,),
        )
        row = cur.fetchone()
    if row is None:
        return jsonify(error="cheque book request not found"), 404
    return jsonify(
        request_id=str(row["request_id"]),
        account_number=row["account_number"],
        leaves=row["leaves"],
        status=row["status"],
        requested_at=row["requested_at"].isoformat(),
        dispatched_at=row["dispatched_at"].isoformat() if row["dispatched_at"] else None,
    )
