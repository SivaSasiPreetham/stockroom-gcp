BEGIN;

CREATE TABLE IF NOT EXISTS public.products (
    id text PRIMARY KEY,
    name text NOT NULL,
    category text NOT NULL,
    price_cents integer NOT NULL CHECK (price_cents >= 0),
    available_qty integer NOT NULL CHECK (available_qty >= 0),
    reorder_level integer NOT NULL CHECK (reorder_level >= 0)
);

CREATE TABLE IF NOT EXISTS public.orders (
    id bigint GENERATED ALWAYS AS IDENTITY (START WITH 1001) PRIMARY KEY,
    request_key uuid NOT NULL UNIQUE,
    status text NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending', 'Shipped', 'Delivered')),
    total_cents bigint NOT NULL DEFAULT 0 CHECK (total_cents >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.order_items (
    order_id bigint NOT NULL REFERENCES public.orders(id),
    product_id text NOT NULL REFERENCES public.products(id),
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price_cents integer NOT NULL CHECK (unit_price_cents >= 0),
    PRIMARY KEY (order_id, product_id)
);

CREATE INDEX IF NOT EXISTS orders_created_at_idx ON public.orders (created_at DESC, id DESC);

DO $grant$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'inventory_rw') THEN
        CREATE ROLE inventory_rw NOLOGIN;
    END IF;
END
$grant$;
GRANT USAGE ON SCHEMA public TO inventory_rw;
GRANT SELECT ON public.products, public.orders, public.order_items TO inventory_rw;
GRANT INSERT ON public.orders, public.order_items TO inventory_rw;
GRANT UPDATE (available_qty) ON public.products TO inventory_rw;
GRANT UPDATE (total_cents, status, updated_at) ON public.orders TO inventory_rw;
GRANT USAGE ON SEQUENCE public.orders_id_seq TO inventory_rw;

COMMIT;
