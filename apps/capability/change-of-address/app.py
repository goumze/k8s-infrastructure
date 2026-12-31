"""Change of Address capability: record a new address and close the previous current one.

The partial unique index on addresses guarantees one current address per customer and type.
The customer row is locked so that concurrent changes are serialised.
"""

from flask import jsonify

from common.db import record_audit
from common.lookups import customer_for_update, customer_or_404
from common.service import actor, create_service
from common.validation import ApiError, json_body, parse_choice, parse_uuid, require_str

app, db = create_service("change-of-address")

ADDRESS_TYPES = {"RESIDENTIAL", "MAILING", "PERMANENT"}


def _serialise(row):
    return {
        "address_id": str(row["address_id"]),
        "address_type": row["address_type"],
        "line1": row["line1"],
        "line2": row["line2"],
        "city": row["city"],
        "state": row["state"],
        "postal_code": row["postal_code"],
        "country": row["country"].strip(),
        "effective_from": row["effective_from"].isoformat(),
    }


@app.get("/api/v1/customers/<customer_id>/addresses")
def list_current_addresses(customer_id):
    customer_id = parse_uuid(customer_id, "customer_id")
    with db.transaction() as cur:
        customer_or_404(cur, customer_id)
        cur.execute(
            "SELECT * FROM addresses WHERE customer_id = %s AND is_current ORDER BY address_type",
            (customer_id,),
        )
        rows = cur.fetchall()
    return jsonify(customer_id=customer_id, addresses=[_serialise(r) for r in rows])


@app.post("/api/v1/customers/<customer_id>/addresses")
def change_address(customer_id):
    customer_id = parse_uuid(customer_id, "customer_id")
    body = json_body()
    address_type = parse_choice(body.get("address_type"), "address_type", ADDRESS_TYPES)
    fields = {
        "line1": require_str(body, "line1", 200),
        "line2": require_str(body, "line2", 200, optional=True),
        "city": require_str(body, "city", 100),
        "state": require_str(body, "state", 100),
        "postal_code": require_str(body, "postal_code", 10),
        "country": require_str(body, "country", 2, optional=True) or "IN",
    }

    with db.transaction() as cur:
        customer = customer_for_update(cur, customer_id)
        if customer["status"] == "CLOSED":
            raise ApiError(409, "customer is closed")
        cur.execute(
            "UPDATE addresses SET is_current = false, effective_to = now() "
            "WHERE customer_id = %s AND address_type = %s AND is_current",
            (customer_id, address_type),
        )
        closed = cur.rowcount
        cur.execute(
            "INSERT INTO addresses (customer_id, address_type, line1, line2, city, state, "
            "postal_code, country, is_current) "
            "VALUES (%s, %s, %s, %s, %s, %s, %s, %s, true) "
            "RETURNING address_id, address_type, line1, line2, city, state, postal_code, "
            "country, effective_from",
            (customer_id, address_type, fields["line1"], fields["line2"], fields["city"],
             fields["state"], fields["postal_code"], fields["country"]),
        )
        row = cur.fetchone()
        record_audit(
            cur, actor(), "ADDRESS_CHANGED", "address", row["address_id"],
            {"customer_id": customer_id, "address_type": address_type, "previous_closed": closed > 0},
        )
    return jsonify(customer_id=customer_id, address=_serialise(row)), 201
