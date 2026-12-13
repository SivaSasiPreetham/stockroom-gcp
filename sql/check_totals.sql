SELECT
    (SELECT COUNT(*) FROM public.products) AS products,
    (SELECT SUM(available_qty) FROM public.products) AS available_units,
    (SELECT COUNT(*) FROM public.orders) AS orders;
