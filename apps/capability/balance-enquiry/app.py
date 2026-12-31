"""Balance Enquiry capability: read the balance snapshot for an account."""

from flask import jsonify

from common.lookups import account_by_number
from common.service import create_service

app, db = create_service("balance-enquiry")


@app.get("/api/v1/accounts/<account_number>/balance")
def get_balance(account_number):
    with db.transaction() as cur:
        account = account_by_number(cur, account_number)
    return jsonify(
        account_number=account["account_number"],
        account_type=account["account_type"],
        currency=account["currency"].strip(),
        status=account["status"],
        ledger_balance=str(account["ledger_balance"]),
        available_balance=str(account["available_balance"]),
        balance_as_of=account["balance_as_of"].isoformat(),
    )
