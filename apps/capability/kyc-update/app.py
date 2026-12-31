"""KYC Update capability: record an identity document reference for a customer.

Raw identity numbers are never accepted or stored. Callers send either the last four
characters (id_number_last4) or a token issued by the upstream KYC provider (id_number_token).
New records start as PENDING; verification is performed by a separate process.
"""

import re

from flask import jsonify

from common.db import record_audit
from common.lookups import customer_for_update, customer_or_404
from common.service import actor, create_service
from common.validation import ApiError, json_body, parse_choice, parse_uuid, require_str

app, db = create_service("kyc-update")

ID_TYPES = {"AADHAAR", "PAN", "PASSPORT", "DRIVING_LICENCE", "VOTER_ID"}
LAST4_PATTERN = re.compile(r"^[0-9A-Za-z]{4}$")


def _serialise(row):
    return {
        "kyc_id": str(row["kyc_id"]),
        "kyc_status": row["kyc_status"],
        "id_type": row["id_type"],
        "id_number_last4": row["id_number_last4"],
        "id_number_token": row["id_number_token"],
        "verified_at": row["verified_at"].isoformat() if row["verified_at"] else None,
        "expires_at": row["expires_at"].isoformat() if row["expires_at"] else None,
        "created_at": row["created_at"].isoformat(),
    }


@app.get("/api/v1/customers/<customer_id>/kyc")
def list_kyc_records(customer_id):
    customer_id = parse_uuid(customer_id, "customer_id")
    with db.transaction() as cur:
        customer_or_404(cur, customer_id)
        cur.execute(
            "SELECT * FROM kyc_records WHERE customer_id = %s ORDER BY created_at DESC",
            (customer_id,),
        )
        rows = cur.fetchall()
    return jsonify(customer_id=customer_id, kyc_records=[_serialise(r) for r in rows])


@app.post("/api/v1/customers/<customer_id>/kyc")
def submit_kyc_update(customer_id):
    customer_id = parse_uuid(customer_id, "customer_id")
    body = json_body()
    if "id_number" in body:
        raise ApiError(400, "raw ID numbers are not accepted; send id_number_last4 or id_number_token")
    id_type = parse_choice(body.get("id_type"), "id_type", ID_TYPES)
    last4 = require_str(body, "id_number_last4", 4, optional=True)
    token = require_str(body, "id_number_token", 128, optional=True)
    if last4 is None and token is None:
        raise ApiError(400, "one of id_number_last4 or id_number_token is required")
    if last4 is not None and not LAST4_PATTERN.match(last4):
        raise ApiError(400, "id_number_last4 must be exactly 4 letters or digits")

    with db.transaction() as cur:
        customer = customer_for_update(cur, customer_id)
        if customer["status"] == "CLOSED":
            raise ApiError(409, "customer is closed")
        cur.execute(
            "INSERT INTO kyc_records (customer_id, kyc_status, id_type, id_number_last4, id_number_token) "
            "VALUES (%s, 'PENDING', %s, %s, %s) RETURNING *",
            (customer_id, id_type, last4, token),
        )
        row = cur.fetchone()
        record_audit(
            cur, actor(), "KYC_SUBMITTED", "kyc_record", row["kyc_id"],
            {"customer_id": customer_id, "id_type": id_type},
        )
    return jsonify(customer_id=customer_id, kyc_record=_serialise(row)), 201
