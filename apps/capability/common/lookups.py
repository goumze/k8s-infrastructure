from common.validation import ApiError


def account_by_number(cur, account_number):
    cur.execute("SELECT * FROM accounts WHERE account_number = %s", (account_number,))
    row = cur.fetchone()
    if row is None:
        raise ApiError(404, "account not found")
    return row


def customer_or_404(cur, customer_id):
    cur.execute("SELECT * FROM customers WHERE customer_id = %s", (customer_id,))
    row = cur.fetchone()
    if row is None:
        raise ApiError(404, "customer not found")
    return row


def customer_for_update(cur, customer_id):
    """Lock the customer row so concurrent writes for the same customer are serialised."""
    cur.execute("SELECT * FROM customers WHERE customer_id = %s FOR UPDATE", (customer_id,))
    row = cur.fetchone()
    if row is None:
        raise ApiError(404, "customer not found")
    return row
