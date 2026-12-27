CREATE OR REPLACE FUNCTION public.get_sale_order_summary(
    p_start_date DATE DEFAULT NULL,
    p_end_date DATE DEFAULT NULL,
    p_member_gender TEXT DEFAULT NULL,
    p_product_type TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'total_sales_value'
)
RETURNS TABLE (
    product_id INTEGER,
    product_name VARCHAR,
    product_type VARCHAR,
    completed_order_count BIGINT,
    purchasing_member_count BIGINT,
    total_quantity_sold NUMERIC,
    total_sales_value NUMERIC,
    latest_order_datetime TIMESTAMP WITHOUT TIME ZONE
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT isfinite(p_start_date) OR NOT isfinite(p_end_date) THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Start and end dates must be finite.';
    END IF;

    IF p_start_date > p_end_date THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Start date must be on or before end date.';
    END IF;

    IF p_member_gender IS NOT NULL AND p_member_gender NOT IN ('F', 'M') THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Member gender must be F or M.';
    END IF;

    IF p_product_type IS NOT NULL AND (
        btrim(p_product_type) = '' OR NOT EXISTS (
            SELECT 1 FROM public.product AS p WHERE p.product_type = p_product_type
        )
    ) THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Product type must match a type in the product catalog.';
    END IF;

    IF p_sort_by IS NULL OR p_sort_by NOT IN (
        'total_sales_value', 'total_quantity_sold', 'completed_order_count', 'latest_order_datetime'
    ) THEN
        RAISE EXCEPTION USING ERRCODE = '22023',
            MESSAGE = 'Sort by must be total_sales_value, total_quantity_sold, completed_order_count, or latest_order_datetime.';
    END IF;

    RETURN QUERY
    WITH product_sales AS (
        SELECT p.id AS product_id,
               p.name AS product_name,
               p.product_type,
               COUNT(DISTINCT o.id) AS completed_order_count,
               COUNT(DISTINCT m.id) AS purchasing_member_count,
               SUM(i.quantity) AS total_quantity_sold,
               -- Historical item prices are unavailable. This estimates sales at current product prices.
               SUM(i.quantity * p.unit_price) AS total_sales_value,
               MAX(o.order_datetime) AS latest_order_datetime
        FROM public.sale_order_item AS i
        JOIN public.sale_order AS o ON o.id = i.sale_order_id
        JOIN public.product AS p ON p.id = i.product_id
        -- Guest orders contribute to sales and order counts. COUNT ignores the missing member.
        LEFT JOIN public.member AS m ON m.id = o.member_id
        WHERE o.status = 'COMPLETED'
          -- The stored timestamp has no time zone. Calendar dates include both endpoints.
          AND (p_start_date IS NULL OR o.order_datetime::DATE >= p_start_date)
          AND (p_end_date IS NULL OR o.order_datetime::DATE <= p_end_date)
          AND (p_member_gender IS NULL OR m.gender::TEXT = p_member_gender)
          AND (p_product_type IS NULL OR p.product_type = p_product_type)
        GROUP BY p.id, p.name, p.product_type
    )
    SELECT s.*
    FROM product_sales AS s
    ORDER BY CASE WHEN p_sort_by = 'total_sales_value' THEN s.total_sales_value END DESC,
             CASE WHEN p_sort_by = 'total_quantity_sold' THEN s.total_quantity_sold END DESC,
             CASE WHEN p_sort_by = 'completed_order_count' THEN s.completed_order_count END DESC,
             CASE WHEN p_sort_by = 'latest_order_datetime' THEN s.latest_order_datetime END DESC,
             s.product_id ASC;
END;
$$;

COMMENT ON FUNCTION public.get_sale_order_summary(DATE, DATE, TEXT, TEXT, TEXT) IS
    'Completed sales grouped by product. Sales value uses current catalog prices because historical item prices are unavailable. Orders without a member contribute to sales and order counts when no gender filter is set, and never increase the purchasing member count.';
