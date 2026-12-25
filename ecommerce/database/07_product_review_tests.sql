-- Run after 06_product_review_function.sql on the seeded shop database.
-- The review fixtures roll back. Identity sequences may skip the fixture IDs.
BEGIN ISOLATION LEVEL REPEATABLE READ;

CREATE TEMP TABLE product_review_test_results (
    test_id TEXT PRIMARY KEY,
    description TEXT NOT NULL,
    passed BOOLEAN NOT NULL
) ON COMMIT DROP;

DO $tests$
DECLARE
    member_ids INTEGER[];
    product_ids INTEGER[];
    first_review_id INTEGER;
    second_review_id INTEGER;
    older_review_id INTEGER;
    other_review_id INTEGER;
    missing_product_id CONSTANT INTEGER := 2147483647;
BEGIN
    SELECT ARRAY(SELECT id FROM public.member ORDER BY id LIMIT 3) INTO member_ids;
    SELECT ARRAY(
        SELECT p.id
        FROM public.product AS p
        WHERE NOT EXISTS (SELECT 1 FROM public.review AS r WHERE r.product_id = p.id)
        ORDER BY p.id LIMIT 3
    ) INTO product_ids;
    IF cardinality(member_ids) < 3 OR cardinality(product_ids) < 3 THEN
        RAISE EXCEPTION 'Product review tests require three members and three products without reviews.';
    END IF;
    IF EXISTS (SELECT 1 FROM public.product WHERE id = missing_product_id) THEN
        RAISE EXCEPTION 'The reserved product ID % exists. Choose an unused ID.', missing_product_id;
    END IF;

    -- Use fixed timestamps to exercise both the sort field and its tie-breaker.
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (member_ids[1], product_ids[1], 5, 'Product review suite <b>literal text</b>',
            '2025-01-01 10:00:00+00', '2025-01-02 10:00:00+00')
    RETURNING id INTO first_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (member_ids[2], product_ids[1], 4, 'Same update time',
            '2025-01-01 11:00:00+00', '2025-01-02 10:00:00+00')
    RETURNING id INTO second_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (member_ids[3], product_ids[1], 3, 'Older update time',
            '2025-01-01 09:00:00+00', '2025-01-01 09:00:00+00')
    RETURNING id INTO older_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (member_ids[1], product_ids[2], 4, 'Other product')
    RETURNING id INTO other_review_id;

    INSERT INTO pg_temp.product_review_test_results VALUES
        ('P01', 'Returns all reviews for the selected product', (
            SELECT count(*) = 3 AND bool_and(product_id = product_ids[1])
            FROM public.get_reviews_by_product(product_ids[1])
        )),
        ('P02', 'Returns reviewer, rating, literal text, and both timestamps', EXISTS (
            SELECT 1
            FROM public.get_reviews_by_product(product_ids[1]) AS r
            JOIN public.member AS m ON m.id = member_ids[1]
            WHERE r.review_id = first_review_id
              AND r.member_id = m.id AND r.member_username = m.username
              AND r.rating = 5 AND r.review_text = 'Product review suite <b>literal text</b>'
              AND r.created_at = TIMESTAMPTZ '2025-01-01 10:00:00+00'
              AND r.updated_at = TIMESTAMPTZ '2025-01-02 10:00:00+00'
        )),
        ('P03', 'Orders by newest update, then descending review ID', (
            SELECT array_agg(r.review_id ORDER BY r.ordinality) IS NOT DISTINCT FROM
                   ARRAY[second_review_id, first_review_id, older_review_id]
            FROM public.get_reviews_by_product(product_ids[1]) WITH ORDINALITY AS r
        )),
        ('P04', 'Keeps reviews for different products separate', (
            SELECT array_agg(review_id) IS NOT DISTINCT FROM ARRAY[other_review_id]
            FROM public.get_reviews_by_product(product_ids[2])
        )),
        ('P05', 'Returns zero rows for an existing product without reviews', NOT EXISTS (
            SELECT 1 FROM public.get_reviews_by_product(product_ids[3])
        )),
        ('P06', 'Returns zero rows for a missing product', NOT EXISTS (
            SELECT 1 FROM public.get_reviews_by_product(missing_product_id)
        )),
        ('P07', 'Returns zero rows for a null product ID', NOT EXISTS (
            SELECT 1 FROM public.get_reviews_by_product(NULL)
        ));
END;
$tests$;

SELECT test_id, description, CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result
FROM pg_temp.product_review_test_results
ORDER BY test_id;

SELECT count(*) AS total, count(*) FILTER (WHERE passed) AS passed,
       count(*) FILTER (WHERE NOT passed) AS failed
FROM pg_temp.product_review_test_results;

DO $assert$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_temp.product_review_test_results WHERE NOT passed) THEN
        RAISE EXCEPTION 'One or more product review tests failed.';
    END IF;
END;
$assert$;

ROLLBACK;
