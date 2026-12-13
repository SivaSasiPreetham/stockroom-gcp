BEGIN;

-- Opening quantities already include the three sample orders below.
-- Rerunning this script preserves current stock, order statuses and prices.
INSERT INTO public.products (id, name, category, price_cents, available_qty, reorder_level) VALUES
    ('P001', 'Keyboard', 'Peripherals', 2500, 100, 15),
    ('P002', 'Mouse', 'Peripherals', 1500, 50, 10),
    ('P003', 'Monitor', 'Displays', 15000, 20, 5),
    ('P004', 'USB-C Hub', 'Connectivity', 3900, 4, 6),
    ('P005', 'Laptop Stand', 'Workspace', 4500, 12, 4),
    ('P006', 'HDMI Cable', 'Connectivity', 900, 0, 5)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.orders (request_key, status, total_cents, created_at, updated_at) VALUES
    ('ac100000-0000-4000-8000-000000000001', 'Delivered', 5500, now() - interval '3 days', now() - interval '1 day'),
    ('ac100000-0000-4000-8000-000000000002', 'Shipped', 15000, now() - interval '2 days', now() - interval '1 day'),
    ('ac100000-0000-4000-8000-000000000003', 'Pending', 7800, now() - interval '1 day', now() - interval '1 day')
ON CONFLICT (request_key) DO NOTHING;

INSERT INTO public.order_items (order_id, product_id, quantity, unit_price_cents)
SELECT o.id, line.product_id, line.qty, line.cents
FROM (VALUES
    ('ac100000-0000-4000-8000-000000000001'::uuid, 'P001', 1, 2500),
    ('ac100000-0000-4000-8000-000000000001'::uuid, 'P002', 2, 1500),
    ('ac100000-0000-4000-8000-000000000002'::uuid, 'P003', 1, 15000),
    ('ac100000-0000-4000-8000-000000000003'::uuid, 'P004', 2, 3900)
) AS line(request_key, product_id, qty, cents)
JOIN public.orders o ON o.request_key = line.request_key
ON CONFLICT (order_id, product_id) DO NOTHING;

COMMIT;
