import hmac
import os
import secrets
from uuid import UUID, uuid4

from flask import Flask, abort, g, redirect, render_template, request, url_for
from psycopg import OperationalError

from db import OrderError, advance_order, connect, create_order

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 32 * 1024
STATUSES = ("Pending", "Shipped", "Delivered")
STOCK_FILTERS = ("All stock", "In stock", "Low stock", "Out of stock")


@app.template_filter("money")
def money(cents):
    return f"${cents // 100:,}.{cents % 100:02d}"


@app.template_filter("order_ref")
def order_ref(order_id):
    return f"ORD-{order_id:04d}"


@app.before_request
def protect_forms():
    if request.endpoint in ("static", "health"):
        return
    token = request.cookies.get("stockroom_form", "")
    if request.method == "POST":
        supplied = request.form.get("csrf", "")
        if not token or not hmac.compare_digest(token.encode(), supplied.encode()):
            abort(400, "Your form expired. Open the page again and retry.")
    g.csrf = token or secrets.token_urlsafe(32)


@app.after_request
def browser_headers(response):
    if getattr(g, "csrf", None):
        response.headers["Cache-Control"] = "no-store"
        if not request.cookies.get("stockroom_form"):
            response.set_cookie("stockroom_form", g.csrf, httponly=True, samesite="Lax",
                                secure=bool(os.environ.get("K_SERVICE")))
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "same-origin"
    response.headers["Content-Security-Policy"] = (
        "default-src 'self'; script-src 'self'; style-src 'self'; "
        "img-src 'self' data:; base-uri 'none'; frame-ancestors 'none'; form-action 'self'"
    )
    return response


@app.get("/healthz")
def health():
    return {"status": "ok"}


@app.get("/")
def dashboard():
    with connect() as conn:
        stock = conn.execute(
            """SELECT count(*) AS products, coalesce(sum(available_qty), 0) AS units
               FROM products"""
        ).fetchone()
        counts = conn.execute(
            "SELECT count(*) AS total, count(*) FILTER (WHERE status = 'Pending') AS pending FROM orders"
        ).fetchone()
        watch = conn.execute(
            """SELECT * FROM products WHERE available_qty <= reorder_level
               ORDER BY available_qty, id LIMIT 5"""
        ).fetchall()
        recent = conn.execute(
            """SELECT o.*, (SELECT sum(quantity) FROM order_items WHERE order_id=o.id) AS units
               FROM orders o ORDER BY created_at DESC, id DESC LIMIT 5"""
        ).fetchall()
    return render_template("dashboard.html", nav="overview", stock=stock, counts=counts,
                           watch=watch, recent=recent)


@app.get("/inventory")
def inventory():
    query = request.args.get("q", "").strip()[:100]
    stock = request.args.get("stock", STOCK_FILTERS[0])
    filters = {"In stock": "available_qty > 0",
               "Low stock": "available_qty > 0 AND available_qty <= reorder_level",
               "Out of stock": "available_qty = 0"}
    if stock not in STOCK_FILTERS:
        stock = STOCK_FILTERS[0]
    # Predicate is selected from constants. All user-supplied search text is bound.
    predicate = filters.get(stock, "TRUE")
    with connect() as conn:
        rows = conn.execute(
            f"""SELECT * FROM products WHERE {predicate}
                AND strpos(lower(id || ' ' || name || ' ' || category), lower(%s)) > 0
                ORDER BY id""", (query,)
        ).fetchall()
    return render_template("inventory.html", nav="inventory", rows=rows, query=query,
                           stock=stock, filters=STOCK_FILTERS)


@app.get("/orders")
def orders():
    query = request.args.get("q", "").strip()[:100]
    status = request.args.get("status", "")
    if status not in STATUSES:
        status = ""
    with connect() as conn:
        rows = conn.execute(
            """SELECT o.*, (SELECT sum(quantity) FROM order_items WHERE order_id=o.id) AS units
               FROM orders o WHERE (%s::text = '' OR o.status = %s)
               AND strpos(lower('ORD-' || o.id::text), lower(%s)) > 0
               ORDER BY created_at DESC, id DESC""", (status, status, query)
        ).fetchall()
    return render_template("orders.html", nav="orders", rows=rows, query=query,
                           status=status, statuses=STATUSES)


def read_lines(rows):
    if not 1 <= len(rows) <= 50:
        raise OrderError("Choose between 1 and 50 order lines.")
    quantities = {}
    for product_id, raw in rows:
        if not product_id:
            raise OrderError("Choose a product on each line.")
        if not raw.isascii() or not raw.isdecimal() or len(raw) > 7 or int(raw) < 1:
            raise OrderError("Enter a whole quantity from 1 to 9,999,999 on each line.")
        if product_id in quantities:
            raise OrderError("Use one line per product. Combine its quantities on that line.")
        quantities[product_id] = int(raw)
    return quantities


@app.route("/orders/new", methods=["GET", "POST"])
def new_order():
    error = None
    key = uuid4()
    lines = [(request.args.get("product", ""), "1")]
    if request.method == "POST":
        products = request.form.getlist("product")
        quantities = request.form.getlist("quantity")
        lines = list(zip(products, quantities))
        try:
            try:
                key = UUID(request.form.get("request_key", ""))
            except ValueError:
                raise OrderError("The order form expired. Check the items and try again.") from None
            if len(products) != len(quantities):
                raise OrderError("Each product needs one quantity.")
            order_id = create_order(key, read_lines(lines))
            return redirect(url_for("order_detail", order_id=order_id, saved=1), code=303)
        except OrderError as exc:
            error = str(exc)
    with connect() as conn:
        catalog = conn.execute("SELECT * FROM products ORDER BY id").fetchall()
    return render_template("new_order.html", nav="orders", catalog=catalog, key=key,
                           lines=lines[:50] or [("", "1")], error=error), (422 if error else 200)


def detail_page(order_id, error=None):
    if order_id > 9223372036854775807:
        abort(404)
    with connect() as conn:
        order = conn.execute("SELECT * FROM orders WHERE id = %s", (order_id,)).fetchone()
        if order is None:
            abort(404)
        lines = conn.execute(
            """SELECT i.*, p.name FROM order_items i JOIN products p ON p.id=i.product_id
               WHERE i.order_id = %s ORDER BY i.product_id""", (order_id,)
        ).fetchall()
    return render_template("order_detail.html", nav="orders", order=order, lines=lines,
                           statuses=STATUSES, error=error), (409 if error else 200)


@app.get("/orders/<int:order_id>")
def order_detail(order_id):
    return detail_page(order_id)


@app.post("/orders/<int:order_id>/status")
def order_status(order_id):
    if order_id > 9223372036854775807:
        abort(404)
    try:
        if not advance_order(order_id, request.form.get("status")):
            abort(404)
    except OrderError as exc:
        return detail_page(order_id, str(exc))
    return redirect(url_for("order_detail", order_id=order_id), code=303)


@app.errorhandler(OperationalError)
def unavailable(exc):
    app.logger.warning("PostgreSQL connection or operation unavailable (%s).", type(exc).__name__)
    return render_template("error.html", code=503, message="The database is temporarily unavailable. Please retry shortly."), 503


@app.errorhandler(400)
@app.errorhandler(404)
@app.errorhandler(413)
def request_error(exc):
    message = "We could not find that page." if exc.code == 404 else exc.description
    return render_template("error.html", code=exc.code, message=message), exc.code
