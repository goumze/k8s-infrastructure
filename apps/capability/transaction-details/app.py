"""Transaction Details capability: list and fetch posted transactions for an account."""

from flask import jsonify, request

from common.lookups import account_by_number
from common.service import create_service
from common.validation import parse_date, parse_uuid, query_int

app, db = create_service("transaction-details")

_COLUMNS = (
    "transaction_id, posted_at, value_date, direction, amount, balance_after, "
    "channel, counterparty_name, reference, description"
)


def _serialise(row):
    return {
        "transaction_id": str(row["transaction_id"]),
        "posted_at": row["posted_at"].isoformat(),
        "value_date": row["value_date"].isoformat(),
        "direction": row["direction"],
        "amount": str(row["amount"]),
        "balance_after": str(row["balance_after"]),
        "channel": row["channel"],
        "counterparty_name": row["counterparty_name"],
        "reference": row["reference"],
        "description": row["description"],
    }


@app.get("/api/v1/accounts/<account_number>/transactions")
def list_transactions(account_number):
    limit = query_int("limit", default=20, minimum=1, maximum=100)
    clauses = ["account_id = %s"]
    params = []
    if request.args.get("from"):
        clauses.append("value_date >= %s")
        params.append(parse_date(request.args["from"], "from"))
    if request.args.get("to"):
        clauses.append("value_date <= %s")
        params.append(parse_date(request.args["to"], "to"))
    params.append(limit)

    with db.transaction() as cur:
        account = account_by_number(cur, account_number)
        cur.execute(
            f"SELECT {_COLUMNS} FROM transactions WHERE {' AND '.join(clauses)} "
            "ORDER BY posted_at DESC, transaction_id DESC LIMIT %s",
            [account["account_id"], *params],
        )
        rows = cur.fetchall()
    return jsonify(account_number=account["account_number"], transactions=[_serialise(r) for r in rows])


@app.get("/api/v1/accounts/<account_number>/transactions/<transaction_id>")
def get_transaction(account_number, transaction_id):
    transaction_id = parse_uuid(transaction_id, "transaction_id")
    with db.transaction() as cur:
        account = account_by_number(cur, account_number)
        cur.execute(
            f"SELECT {_COLUMNS} FROM transactions WHERE account_id = %s AND transaction_id = %s",
            (account["account_id"], transaction_id),
        )
        row = cur.fetchone()
    if row is None:
        return jsonify(error="transaction not found"), 404
    return jsonify(account_number=account["account_number"], transaction=_serialise(row))
