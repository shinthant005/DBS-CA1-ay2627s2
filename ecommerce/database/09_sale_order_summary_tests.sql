-- Apply 08_sale_order_summary_function.sql and run this script in a fresh session.
-- Run on the seeded shop database with at least one F member and one M member.
-- Fixtures use explicit IDs, so rolling back also leaves the original sequences untouched.
BEGIN ISOLATION LEVEL REPEATABLE READ;

CREATE TEMP TABLE sale_order_summary_test_results (
    test_id TEXT PRIMARY KEY,
    description TEXT NOT NULL,
    passed BOOLEAN NOT NULL
) ON COMMIT DROP;

-- Independent reference for the current shop data. First reduce items to one row
-- per order and product. COUNT(*) then counts orders, and the order FK identifies members.
WITH order_products AS (
    SELECT i.sale_order_id, i.product_id, SUM(i.quantity) AS quantity
    FROM public.sale_order_item AS i
    GROUP BY i.sale_order_id, i.product_id
), expected AS (
    SELECT p.id, p.name, p.product_type, COUNT(*), COUNT(DISTINCT o.member_id),
           SUM(op.quantity), SUM(op.quantity) * p.unit_price, MAX(o.order_datetime)
    FROM public.product AS p
    JOIN order_products AS op ON op.product_id = p.id
    JOIN public.sale_order AS o ON o.id = op.sale_order_id
    WHERE o.status = 'COMPLETED'
    GROUP BY p.id
), actual AS (
    SELECT * FROM public.get_sale_order_summary()
), differences AS (
    (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
    UNION ALL
    (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
)
INSERT INTO pg_temp.sale_order_summary_test_results
SELECT 'S01', 'Unfiltered summary matches independent calculations for every product',
       EXISTS (SELECT 1 FROM expected) AND NOT EXISTS (SELECT 1 FROM differences);

DO $tests$
DECLARE
    female_id INTEGER;
    male_id INTEGER;
    product_base INTEGER;
    order_base INTEGER;
    item_base INTEGER;
    primary_type TEXT;
    other_type TEXT;
    unsold_type TEXT;
    invalid_case RECORD;
    rejected BOOLEAN;
BEGIN
    SELECT MIN(m.id) FILTER (WHERE m.gender = 'F'), MIN(m.id) FILTER (WHERE m.gender = 'M')
    INTO female_id, male_id
    FROM public.member AS m;
    IF female_id IS NULL OR male_id IS NULL THEN
        RAISE EXCEPTION 'Sales summary tests require at least one F member and one M member.';
    END IF;

    SELECT LEAST(MIN(id), 0) - 8 INTO product_base FROM public.product;
    SELECT LEAST(MIN(id), 0) - 9 INTO order_base FROM public.sale_order;
    SELECT LEAST(MIN(id), 0) - 17 INTO item_base FROM public.sale_order_item;
    primary_type := format('Sale summary test %s main', product_base);
    other_type := format('Sale summary test %s other', product_base);
    unsold_type := format('Sale summary test %s unsold', product_base);

    INSERT INTO public.product (id, name, unit_price, product_type) VALUES
        (product_base + 1, 'Test Alpha', 20, primary_type),
        (product_base + 2, 'Test Beta', 3, primary_type),
        (product_base + 3, 'Test Gamma', 5, primary_type),
        (product_base + 4, 'Test Delta', 5, other_type),
        (product_base + 5, 'Test Cancelled', 8, unsold_type),
        (product_base + 6, 'Test Packing', 8, unsold_type),
        (product_base + 7, 'Test Guest', 3, other_type);

    INSERT INTO public.sale_order (id, member_id, order_datetime, status) VALUES
        (order_base + 1, male_id,   '2090-06-09 23:59:59.999999', 'COMPLETED'),
        (order_base + 2, female_id, '2090-06-10 00:00:00',        'COMPLETED'),
        (order_base + 3, female_id, '2090-06-10 23:59:59.999999', 'COMPLETED'),
        (order_base + 4, male_id,   '2090-06-11 00:00:00',        'COMPLETED'),
        (order_base + 5, NULL,      '2090-06-10 12:00:00',        'COMPLETED'),
        (order_base + 6, male_id,   '2090-06-10 12:30:00',        'CANCELLED'),
        (order_base + 7, female_id, '2090-06-10 13:30:00',        'PACKING'),
        (order_base + 8, male_id,   '2090-06-12 09:00:00',        'COMPLETED');

    -- Alpha has two lines on order 2, repeat buyers, a guest, and non-completed lines.
    -- Gamma and Delta tie on all four metrics, so their product IDs determine the order.
    INSERT INTO public.sale_order_item (id, sale_order_id, product_id, quantity) VALUES
        (item_base + 1,  order_base + 1, product_base + 1, 1),
        (item_base + 2,  order_base + 2, product_base + 1, 2),
        (item_base + 3,  order_base + 2, product_base + 1, 0.5),
        (item_base + 4,  order_base + 3, product_base + 1, 1),
        (item_base + 5,  order_base + 4, product_base + 1, 2),
        (item_base + 6,  order_base + 5, product_base + 1, 1.5),
        (item_base + 7,  order_base + 6, product_base + 1, 100),
        (item_base + 8,  order_base + 7, product_base + 1, 200),
        (item_base + 9,  order_base + 2, product_base + 2, 23),
        (item_base + 10, order_base + 3, product_base + 3, 1),
        (item_base + 11, order_base + 8, product_base + 3, 2),
        (item_base + 12, order_base + 3, product_base + 4, 1),
        (item_base + 13, order_base + 8, product_base + 4, 2),
        (item_base + 14, order_base + 6, product_base + 5, 3),
        (item_base + 15, order_base + 7, product_base + 6, 4),
        (item_base + 16, order_base + 5, product_base + 7, 1.5);

    INSERT INTO pg_temp.sale_order_summary_test_results VALUES
        ('S02', 'Joins member, order, item and catalog data', EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_member_gender => 'F') AS s
            WHERE s.product_id = product_base + 1 AND s.product_name = 'Test Alpha'
              AND s.product_type = primary_type AND s.purchasing_member_count = 1
              AND s.completed_order_count = 2 AND s.total_quantity_sold = 3.5
              AND s.total_sales_value = 70
        )),
        ('S03', 'Includes completed order lines', EXISTS (
            SELECT 1 FROM public.get_sale_order_summary() AS s
            WHERE s.product_id = product_base + 2 AND s.completed_order_count = 1
              AND s.total_quantity_sold = 23 AND s.total_sales_value = 69
        )),
        ('S04', 'Excludes products appearing only on cancelled orders', NOT EXISTS (
            SELECT 1 FROM public.get_sale_order_summary() AS s WHERE s.product_id = product_base + 5
        )),
        ('S05', 'Excludes products appearing only on packing orders', NOT EXISTS (
            SELECT 1 FROM public.get_sale_order_summary() AS s WHERE s.product_id = product_base + 6
        )),
        ('S06', 'Filters by start date alone', EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_start_date => DATE '2090-06-10') AS s
            WHERE s.product_id = product_base + 1 AND s.completed_order_count = 4
              AND s.total_quantity_sold = 7
        )),
        ('S07', 'Filters by end date alone', EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_end_date => DATE '2090-06-10') AS s
            WHERE s.product_id = product_base + 1 AND s.completed_order_count = 4
              AND s.total_quantity_sold = 6
        )),
        ('S08', 'Filters by member gender alone', EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_member_gender => 'F') AS s
            WHERE s.product_id = product_base + 1 AND s.completed_order_count = 2
              AND s.purchasing_member_count = 1 AND s.total_quantity_sold = 3.5
        ) AND EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_member_gender => 'M') AS s
            WHERE s.product_id = product_base + 1 AND s.completed_order_count = 2
              AND s.purchasing_member_count = 1 AND s.total_quantity_sold = 3
        )),
        ('S09', 'Filters by catalog product type alone', (
            SELECT array_agg(s.product_id ORDER BY s.product_id) IS NOT DISTINCT FROM
                   ARRAY[product_base + 1, product_base + 2, product_base + 3]
            FROM public.get_sale_order_summary(p_product_type => primary_type) AS s
        )),
        ('S10', 'Combines all four filters with grouped calculations and quantity sorting', (
            SELECT array_agg(s.product_id ORDER BY s.ordinality) IS NOT DISTINCT FROM
                       ARRAY[product_base + 2, product_base + 1, product_base + 3]
               AND array_agg(s.total_quantity_sold ORDER BY s.ordinality) IS NOT DISTINCT FROM
                       ARRAY[23, 3.5, 1]::NUMERIC[]
            FROM public.get_sale_order_summary(DATE '2090-06-10', DATE '2090-06-10',
                'F', primary_type, 'total_quantity_sold') WITH ORDINALITY AS s
        )),
        ('S11', 'Includes midnight and the last microsecond of the selected day', EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(DATE '2090-06-10', DATE '2090-06-10') AS s
            WHERE s.product_id = product_base + 1 AND s.completed_order_count = 3
              AND s.total_quantity_sold = 5 AND s.purchasing_member_count = 1
              AND s.latest_order_datetime = TIMESTAMP '2090-06-10 23:59:59.999999'
        )),
        ('S12', 'Groups each product and calculates both counts, both sums and the maximum', NOT EXISTS (
            WITH expected(product_id, orders, members, quantity, value, latest) AS (
                VALUES (product_base + 1, 5, 2, 8, 160, TIMESTAMP '2090-06-11 00:00:00'),
                       (product_base + 2, 1, 1, 23, 69, TIMESTAMP '2090-06-10 00:00:00'),
                       (product_base + 3, 2, 2, 3, 15, TIMESTAMP '2090-06-12 09:00:00'),
                       (product_base + 4, 2, 2, 3, 15, TIMESTAMP '2090-06-12 09:00:00'),
                       (product_base + 7, 1, 0, 1.5, 4.5, TIMESTAMP '2090-06-10 12:00:00')
            ), actual AS (
                SELECT s.product_id, s.completed_order_count, s.purchasing_member_count,
                       s.total_quantity_sold, s.total_sales_value, s.latest_order_datetime
                FROM public.get_sale_order_summary() AS s
                WHERE s.product_id BETWEEN product_base + 1 AND product_base + 7
            )
            (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
            UNION ALL
            (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
        )),
        ('S13', 'Excludes guest-only sales when a gender filter is selected', NOT EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_member_gender => 'F') AS s
            WHERE s.product_id = product_base + 7
        ) AND NOT EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_member_gender => 'M') AS s
            WHERE s.product_id = product_base + 7
        )),
        ('S14', 'Sorts by sales value with product ID as tie-breaker', (
            SELECT array_agg(s.product_id ORDER BY s.ordinality) IS NOT DISTINCT FROM
                   ARRAY[product_base + 1, product_base + 2, product_base + 3, product_base + 4]
            FROM public.get_sale_order_summary(p_sort_by => 'total_sales_value') WITH ORDINALITY AS s
            WHERE s.product_id BETWEEN product_base + 1 AND product_base + 4
        )),
        ('S15', 'Sorts by quantity with product ID as tie-breaker', (
            SELECT array_agg(s.product_id ORDER BY s.ordinality) IS NOT DISTINCT FROM
                   ARRAY[product_base + 2, product_base + 1, product_base + 3, product_base + 4]
            FROM public.get_sale_order_summary(p_sort_by => 'total_quantity_sold') WITH ORDINALITY AS s
            WHERE s.product_id BETWEEN product_base + 1 AND product_base + 4
        )),
        ('S16', 'Sorts by distinct order count with product ID as tie-breaker', (
            SELECT array_agg(s.product_id ORDER BY s.ordinality) IS NOT DISTINCT FROM
                   ARRAY[product_base + 1, product_base + 3, product_base + 4, product_base + 2]
            FROM public.get_sale_order_summary(p_sort_by => 'completed_order_count') WITH ORDINALITY AS s
            WHERE s.product_id BETWEEN product_base + 1 AND product_base + 4
        )),
        ('S17', 'Sorts by latest order timestamp with product ID as tie-breaker', (
            SELECT array_agg(s.product_id ORDER BY s.ordinality) IS NOT DISTINCT FROM
                   ARRAY[product_base + 3, product_base + 4, product_base + 1, product_base + 2]
            FROM public.get_sale_order_summary(p_sort_by => 'latest_order_datetime') WITH ORDINALITY AS s
            WHERE s.product_id BETWEEN product_base + 1 AND product_base + 4
        )),
        ('S18', 'Uses sales value sorting by default', (
            SELECT array_agg(s.product_id ORDER BY s.ordinality) IS NOT DISTINCT FROM
                   ARRAY[product_base + 1, product_base + 2, product_base + 3, product_base + 4]
            FROM public.get_sale_order_summary() WITH ORDINALITY AS s
            WHERE s.product_id BETWEEN product_base + 1 AND product_base + 4
        )),
        ('S19', 'Returns zero rows for a valid catalog type with no completed sales', NOT EXISTS (
            SELECT 1 FROM public.get_sale_order_summary(p_product_type => unsold_type)
        ));

    FOR invalid_case IN
        SELECT * FROM (VALUES
            ('S20', 'Rejects a reversed date range', DATE '2090-06-11', DATE '2090-06-10',
                NULL, NULL, 'total_sales_value', 'Start date must be on or before end date.'),
            ('S21', 'Rejects an unsupported sort key', NULL, NULL, NULL, NULL,
                'customer_name', 'Sort by must be %'),
            ('S22', 'Rejects SQL fragments as sort keys', NULL, NULL, NULL, NULL,
                'total_sales_value DESC; SELECT 1; --', 'Sort by must be %'),
            ('S23', 'Rejects an explicit NULL sort key', NULL, NULL, NULL, NULL,
                NULL, 'Sort by must be %'),
            ('S24', 'Rejects a gender outside the supported codes', NULL, NULL, 'FEMALE', NULL,
                'total_sales_value', 'Member gender must be F or M.'),
            ('S25', 'Rejects a product type absent from the catalog', NULL, NULL, NULL,
                primary_type || ' missing', 'total_sales_value', 'Product type must match %'),
            ('S26', 'Rejects a blank product type', NULL, NULL, NULL, '   ',
                'total_sales_value', 'Product type must match %'),
            ('S27', 'Rejects a non-finite date', NULL, DATE 'infinity', NULL, NULL,
                'total_sales_value', 'Start and end dates must be finite.')
        ) AS cases(test_id, description, start_date, end_date, gender, product_type, sort_by, message)
    LOOP
        rejected := FALSE;
        BEGIN
            PERFORM * FROM public.get_sale_order_summary(invalid_case.start_date, invalid_case.end_date,
                invalid_case.gender, invalid_case.product_type, invalid_case.sort_by);
        EXCEPTION WHEN invalid_parameter_value THEN
            rejected := SQLERRM LIKE invalid_case.message;
        END;

        INSERT INTO pg_temp.sale_order_summary_test_results
        VALUES (invalid_case.test_id, invalid_case.description, rejected);
    END LOOP;
END;
$tests$;

SELECT test_id, description, CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result
FROM pg_temp.sale_order_summary_test_results
ORDER BY test_id;

SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE passed) AS passed,
       COUNT(*) FILTER (WHERE NOT passed) AS failed
FROM pg_temp.sale_order_summary_test_results;

DO $assert$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_temp.sale_order_summary_test_results WHERE NOT passed) THEN
        RAISE EXCEPTION 'One or more sales order summary tests failed.';
    END IF;
END;
$assert$;

ROLLBACK;
