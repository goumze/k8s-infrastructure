"""Statement Request capability: queue a statement for an account and report its status."""

from flask import jsonify

from common.db import record_audit
from common.lookups import account_by_number
from common.service import actor, create_service
from common.validation import ApiError, json_body, parse_choice, parse_date, parse_uuid, required

app, db = create_service("statement-request")

DELIVERY_MODES = {"EMAIL", "POST", "PORTAL"}


@app.post("/api/v1/accounts/<account_number>/statements")
def request_statement(account_number):
    body = json_body()
    required(body, "period_from", "period_to", "delivery_mode")
    period_from = parse_date(body["period_from"], "period_from")
    period_to = parse_date(body["period_to"], "period_to")
    if period_to < period_from:
        raise ApiError(400, "period_to must not be before period_from")
    delivery_mode = parse_choice(body["delivery_mode"], "delivery_mode", DELIVERY_MODES)

    with db.transaction() as cur:
        account = account_by_number(cur, account_number)
        if account["status"] == "CLOSED":
            raise ApiError(409, "account is closed")
        cur.execute(
            "INSERT INTO statement_requests (account_id, period_from, period_to, delivery_mode) "
            "VALUES (%s, %s, %s, %s) RETURNING request_id, status, requested_at",
            (account["account_id"], period_from, period_to, delivery_mode),
        )
        row = cur.fetchone()
        record_audit(
            cur, actor(), "STATEMENT_REQUESTED", "statement_request", row["request_id"],
            {"account_number": account_number, "period_from": period_from.isoformat(),
             "period_to": period_to.isoformat(), "delivery_mode": delivery_mode},
        )
    return jsonify(
        request_id=str(row["request_id"]),
        status=row["status"],
        requested_at=row["requested_at"].isoformat(),
    ), 201


@app.get("/api/v1/statements/<request_id>")
def get_statement_request(request_id):
    request_id = parse_uuid(request_id, "request_id")
    with db.transaction() as cur:
        cur.execute(
            "SELECT s.request_id, s.period_from, s.period_to, s.delivery_mode, s.status, "
            "s.requested_at, s.completed_at, a.account_number "
            "FROM statement_requests s JOIN accounts a ON a.account_id = s.account_id "
            "WHERE s.request_id = %s",
            (request_id,),
        )
        row = cur.fetchone()
    if row is None:
        return jsonify(error="statement request not found"), 404
    return jsonify(
        request_id=str(row["request_id"]),
        account_number=row["account_number"],
        period_from=row["period_from"].isoformat(),
        period_to=row["period_to"].isoformat(),
        delivery_mode=row["delivery_mode"],
        status=row["status"],
        requested_at=row["requested_at"].isoformat(),
        completed_at=row["completed_at"].isoformat() if row["completed_at"] else None,
    )
