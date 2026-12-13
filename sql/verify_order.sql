SELECT o.id, p.name, i.quantity,
       ROUND(i.unit_price_cents / 100.0, 2) AS unit_usd,
       ROUND(o.total_cents / 100.0, 2) AS total_usd,
       o.status, p.available_qty
FROM public.orders AS o
JOIN public.order_items AS i ON i.order_id = o.id
JOIN public.products AS p ON p.id = i.product_id
WHERE o.id = 1004;
