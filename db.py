import os

import psycopg
from psycopg.rows import dict_row


class OrderError(ValueError):
    pass


def connect():
    return psycopg.connect(
        host=os.environ["DB_HOST"],
        port=int(os.environ.get("DB_PORT", "5432")),
        dbname=os.environ["DB_NAME"],
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        connect_timeout=8,
        options="-c timezone=UTC -c statement_timeout=10000",
        row_factory=dict_row,
    )


def create_order(request_key, quantities):
    with connect() as conn:
        order = conn.execute(
            """INSERT INTO orders (request_key) VALUES (%s)
               ON CONFLICT (request_key) DO NOTHING RETURNING id""", (request_key,)
        ).fetchone()
        if order is None:
            existing = conn.execute(
                "SELECT id FROM orders WHERE request_key = %s", (request_key,)
            ).fetchone()
            lines = conn.execute(
                "SELECT product_id, quantity FROM order_items WHERE order_id = %s",
                (existing["id"],),
            ).fetchall()
            if {line["product_id"]: line["quantity"] for line in lines} != quantities:
                raise OrderError("This form already created an order. Open Create order to start another.")
            return existing["id"]

        # All writers lock products in the same order. Failure rolls back the entire order.
        products = conn.execute(
            """SELECT id, name, price_cents, available_qty FROM products
               WHERE id = ANY(%s) ORDER BY id FOR UPDATE""", (list(quantities),)
        ).fetchall()
        if len(products) != len(quantities):
            raise OrderError("A selected product could not be found. Choose from the list.")
        total = 0
        for product in products:
            qty = quantities[product["id"]]
            if qty > product["available_qty"]:
                raise OrderError(
                    f'Only {product["available_qty"]} units of {product["name"]} are available. '
                    "Change the quantity and try again."
                )
            total += qty * product["price_cents"]
            conn.execute(
                """INSERT INTO order_items (order_id, product_id, quantity, unit_price_cents)
                   VALUES (%s, %s, %s, %s)""",
                (order["id"], product["id"], qty, product["price_cents"]),
            )
            conn.execute(
                "UPDATE products SET available_qty = available_qty - %s WHERE id = %s",
                (qty, product["id"]),
            )
        conn.execute("UPDATE orders SET total_cents = %s WHERE id = %s", (total, order["id"]))
        return order["id"]


def advance_order(order_id, requested):
    previous = {"Shipped": "Pending", "Delivered": "Shipped"}
    if requested not in previous:
        raise OrderError("Choose the next status shown on the order.")
    with connect() as conn:
        order = conn.execute(
            "SELECT status FROM orders WHERE id = %s FOR UPDATE", (order_id,)
        ).fetchone()
        if order is None:
            return False
        if order["status"] == requested:
            return True
        if order["status"] != previous[requested]:
            raise OrderError(f'This order is already {order["status"].lower()}. Check its current status.')
        conn.execute(
            "UPDATE orders SET status = %s, updated_at = now() WHERE id = %s",
            (requested, order_id),
        )
        return True
