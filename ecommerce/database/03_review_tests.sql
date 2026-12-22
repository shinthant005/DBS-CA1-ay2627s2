-- ST0525 DBS CA1 | HydroMax Shop | Review database tests
-- Run in a fresh pgAdmin Query Tool tab after applying 01_create_tables.sql
-- and 02_review_functions.sql to the seeded shop database.
-- The Messages tab lists the 17 test results, and the SELECTs return grids.
-- All fixture rows and temporary objects are rolled back at the end.
-- PostgreSQL identity sequences can skip values after a rollback.

BEGIN ISOLATION LEVEL REPEATABLE READ;

CREATE TEMP TABLE review_test_results (
    test_id TEXT PRIMARY KEY,
    description TEXT NOT NULL,
    expected TEXT NOT NULL,
    observed TEXT NOT NULL,
    passed BOOLEAN NOT NULL
) ON COMMIT DROP;

-- An exception block gives each negative case its own subtransaction. Check
-- both SQLSTATE and message so an unrelated database error fails the test.
CREATE FUNCTION pg_temp.expect_review_error(
    test_id TEXT, description TEXT, test_sql TEXT, expected_message TEXT
)
RETURNS VOID
LANGUAGE plpgsql
AS $expect_error$
DECLARE
    actual_state TEXT;
    actual_message TEXT;
BEGIN
    BEGIN
        EXECUTE test_sql;
        -- An unexpected success must roll back its writes as well.
        RAISE SQLSTATE 'PCA01' USING MESSAGE = 'Call unexpectedly succeeded.';
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE,
                                actual_message = MESSAGE_TEXT;
    END;

    INSERT INTO pg_temp.review_test_results VALUES (
        test_id, description, 'P0001 | ' || expected_message,
        actual_state || ' | ' || actual_message,
        actual_state = 'P0001' AND actual_message = expected_message
    );
END;
$expect_error$;

DO $review_suite$
DECLARE
    owner_id INTEGER;
    owner_product_id INTEGER;
    owner_product_name VARCHAR;
    other_id INTEGER;
    other_product_id INTEGER;
    ineligible_product_id INTEGER;
    missing_review_id CONSTANT INTEGER := 2147483647;
    ownership_error CONSTANT TEXT := 'Review not found or permission denied.';
    owner_review_id INTEGER;
    other_review_id INTEGER;
    returned_id INTEGER;
    created_review public.review%ROWTYPE;
    updated_review public.review%ROWTYPE;
    owner_review_ids INTEGER[];
    retrieved_ids INTEGER[];
    retrieved_review RECORD;
    empty_count INTEGER;
    parent_id INTEGER;
    reply_id INTEGER;
    nested_id INTEGER;
    comment_count_before INTEGER;
    matching_thread_count INTEGER;
    comment_count_after_denial INTEGER;
    comment_count_after_delete INTEGER;
    review_count_after_delete INTEGER;
    owner_list_has_deleted_review BOOLEAN;
    other_review_present BOOLEAN;
    test_result RECORD;
BEGIN
    -- Pick real USER members and completed purchases, ignoring products the
    -- member already reviewed. The second member starts with an empty list.
    SELECT m.id, p.id, p.name
    INTO owner_id, owner_product_id, owner_product_name
    FROM public.member m
    JOIN public.member_role mr ON mr.id = m.role AND mr.name = 'USER'
    JOIN public.sale_order so ON so.member_id = m.id AND so.status = 'COMPLETED'
    JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
    JOIN public.product p ON p.id = soi.product_id
    WHERE NOT EXISTS (
        SELECT 1 FROM public.review r WHERE r.member_id = m.id AND r.product_id = p.id
    )
    ORDER BY m.id, p.id
    LIMIT 1;

    SELECT m.id, soi.product_id
    INTO other_id, other_product_id
    FROM public.member m
    JOIN public.member_role mr ON mr.id = m.role AND mr.name = 'USER'
    JOIN public.sale_order so ON so.member_id = m.id AND so.status = 'COMPLETED'
    JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
    WHERE m.id <> owner_id
      AND NOT EXISTS (SELECT 1 FROM public.review r WHERE r.member_id = m.id)
    ORDER BY m.id, soi.product_id
    LIMIT 1;

    SELECT p.id INTO ineligible_product_id
    FROM public.product p
    WHERE NOT EXISTS (
        SELECT 1 FROM public.sale_order so
        JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
        WHERE so.member_id = owner_id AND soi.product_id = p.id AND so.status = 'COMPLETED'
    )
      AND NOT EXISTS (
        SELECT 1 FROM public.review r WHERE r.member_id = owner_id AND r.product_id = p.id
    )
    ORDER BY p.id
    LIMIT 1;

    IF owner_id IS NULL OR other_id IS NULL OR ineligible_product_id IS NULL THEN
        RAISE EXCEPTION 'Test setup requires two USER members with eligible purchases, an empty review list for the second member, and an ineligible product for the owner.';
    END IF;

    RAISE NOTICE 'Fixtures use owner %, eligible product %, other member %, comparison product %, ineligible product %',
        owner_id, owner_product_id, other_id, other_product_id, ineligible_product_id;

    -- C01 uses the production create function for the review fixture. Verify
    -- its returned ID identifies the inserted owner, product, rating and text.
    owner_review_id := public.create_review(owner_id, owner_product_id, 4, '  SQL suite review  ');
    SELECT * INTO created_review FROM public.review WHERE id = owner_review_id;

    INSERT INTO pg_temp.review_test_results VALUES (
        'C01', 'Create a review for a completed purchase',
        'Returned ID identifies the new review with the selected owner, product, rating 4 and trimmed text.',
        format('ID %s, member %s, product %s, rating %s, text %L', created_review.id,
            created_review.member_id, created_review.product_id, created_review.rating, created_review.review_text),
        created_review.id IS NOT NULL AND created_review.member_id = owner_id
            AND created_review.product_id = owner_product_id AND created_review.rating = 4
            AND created_review.review_text = 'SQL suite review'
    );

    -- C02 and C03 use the second member's untouched eligible purchase so only
    -- the field under test is invalid. C04 reuses the successful member/product.
    PERFORM pg_temp.expect_review_error('C02', 'Reject a create rating above 5',
        format('SELECT public.create_review(%s, %s, 6, %L)', other_id, other_product_id, 'Valid text'),
        'Rating must be between 1 and 5.');
    PERFORM pg_temp.expect_review_error('C03', 'Reject empty review text on create',
        format('SELECT public.create_review(%s, %s, 4, %L)', other_id, other_product_id, ''),
        'Review text cannot be empty.');
    PERFORM pg_temp.expect_review_error('C04', 'Reject a second review for the same member and product',
        format('SELECT public.create_review(%s, %s, 4, %L)', owner_id, owner_product_id, 'Duplicate review'),
        'You have already reviewed this product.');
    PERFORM pg_temp.expect_review_error('C05', 'Reject a product without a completed purchase',
        format('SELECT public.create_review(%s, %s, 4, %L)', owner_id, ineligible_product_id, 'Valid text'),
        'You can only review products from completed orders.');

    -- R02 runs before creating the comparison review for the second member.
    SELECT COUNT(*) INTO empty_count FROM public.get_reviews(other_id);
    INSERT INTO pg_temp.review_test_results VALUES (
        'R02', 'Retrieve reviews for a member with an empty list', '0 rows',
        format('%s rows for member %s', empty_count, other_id), empty_count = 0
    );

    -- R01 compares the returned IDs with the owner's rows while another
    -- member also has a review. This makes an ownership leak observable.
    other_review_id := public.create_review(other_id, other_product_id, 3, 'SQL suite comparison review');
    SELECT ARRAY(SELECT r.id FROM public.review r WHERE r.member_id = owner_id ORDER BY r.id)
    INTO owner_review_ids;
    SELECT ARRAY(SELECT r.review_id FROM public.get_reviews(owner_id) r ORDER BY r.review_id)
    INTO retrieved_ids;

    INSERT INTO pg_temp.review_test_results VALUES (
        'R01', 'Retrieve only the selected member''s reviews',
        format('IDs %s include fixture %s and exclude member %s''s review %s',
            owner_review_ids, owner_review_id, other_id, other_review_id),
        format('Retrieved IDs %s', retrieved_ids),
        retrieved_ids = owner_review_ids AND owner_review_id = ANY(retrieved_ids)
            AND other_review_id <> ALL(retrieved_ids)
    );

    -- R03 verifies the joined product name, stored values and timestamps.
    SELECT * INTO retrieved_review
    FROM public.get_reviews(owner_id) r WHERE r.review_id = owner_review_id;
    INSERT INTO pg_temp.review_test_results VALUES (
        'R03', 'Verify product name and returned review details',
        format('Product %L (ID %s), rating 4, text %L and both stored timestamps',
            owner_product_name, owner_product_id, 'SQL suite review'),
        format('Product %L (ID %s), rating %s, text %L, created %s, updated %s',
            retrieved_review.product_name, retrieved_review.product_id, retrieved_review.rating,
            retrieved_review.review_text, retrieved_review.created_at, retrieved_review.updated_at),
        retrieved_review.review_id IS NOT NULL AND retrieved_review.product_id = owner_product_id
            AND retrieved_review.product_name IS NOT DISTINCT FROM owner_product_name
            AND retrieved_review.rating = 4 AND retrieved_review.review_text = 'SQL suite review'
            AND retrieved_review.created_at IS NOT DISTINCT FROM created_review.created_at
            AND retrieved_review.updated_at IS NOT DISTINCT FROM created_review.updated_at
    );

    IF EXISTS (SELECT 1 FROM public.review WHERE id = missing_review_id) THEN
        RAISE EXCEPTION 'The reserved missing review ID % exists. Choose an unused positive integer.', missing_review_id;
    END IF;

    -- U01 uses the returned temporary review ID. CURRENT_TIMESTAMP is fixed
    -- within this transaction, so verify the timestamp against that value.
    returned_id := public.update_review(owner_id, owner_review_id, 5, '  SQL suite updated review  ');
    SELECT * INTO updated_review FROM public.review WHERE id = owner_review_id;
    INSERT INTO pg_temp.review_test_results VALUES (
        'U01', 'Update the rating and text of an owned review',
        format('Returned ID %s, rating 5, trimmed new text, original owner, product and creation time', owner_review_id),
        format('Returned ID %s, member %s, product %s, rating %s, text %L, updated %s',
            returned_id, updated_review.member_id, updated_review.product_id, updated_review.rating,
            updated_review.review_text, updated_review.updated_at),
        returned_id IS NOT DISTINCT FROM owner_review_id AND updated_review.id IS NOT NULL
            AND updated_review.member_id = owner_id AND updated_review.product_id = owner_product_id
            AND updated_review.rating = 5 AND updated_review.review_text = 'SQL suite updated review'
            AND updated_review.created_at = created_review.created_at
            AND updated_review.updated_at = CURRENT_TIMESTAMP
    );

    PERFORM pg_temp.expect_review_error('U02', 'Reject an update rating below 1',
        format('SELECT public.update_review(%s, %s, 0, %L)', owner_id, owner_review_id, 'Valid text'),
        'Rating must be between 1 and 5.');
    PERFORM pg_temp.expect_review_error('U03', 'Reject whitespace-only text on update',
        format('SELECT public.update_review(%s, %s, 5, %L)', owner_id, owner_review_id, '   '),
        'Review text cannot be empty.');
    PERFORM pg_temp.expect_review_error('U04', 'Reject an update by another member',
        format('SELECT public.update_review(%s, %s, 5, %L)', other_id, owner_review_id, 'Unauthorized update'),
        ownership_error);
    PERFORM pg_temp.expect_review_error('U05', 'Reject an update for a nonexistent review ID',
        format('SELECT public.update_review(%s, %s, 5, %L)', owner_id, missing_review_id, 'Valid text'),
        ownership_error);

    -- Seed valid comments on the one temporary review. The two replies use a
    -- parent from the same review, as required by the composite foreign key.
    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (owner_review_id, other_id, 'SQL suite top-level comment') RETURNING id INTO parent_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (owner_review_id, owner_id, parent_id, 'SQL suite reply') RETURNING id INTO reply_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (owner_review_id, other_id, reply_id, 'SQL suite nested reply') RETURNING id INTO nested_id;

    SELECT COUNT(*), COUNT(*) FILTER (WHERE
        (id = parent_id AND member_id = other_id AND parent_comment_id IS NULL)
        OR (id = reply_id AND member_id = owner_id AND parent_comment_id = parent_id)
        OR (id = nested_id AND member_id = other_id AND parent_comment_id = reply_id))
    INTO comment_count_before, matching_thread_count
    FROM public.comment WHERE review_id = owner_review_id;

    -- Try both rejected deletes while the owner's review still exists.
    PERFORM pg_temp.expect_review_error('D02', 'Reject deletion by another member',
        format('SELECT public.delete_review(%s, %s)', other_id, owner_review_id), ownership_error);
    PERFORM pg_temp.expect_review_error('D03', 'Reject deletion of a nonexistent review ID',
        format('SELECT public.delete_review(%s, %s)', owner_id, missing_review_id), ownership_error);

    SELECT COUNT(*) INTO comment_count_after_denial FROM public.comment WHERE review_id = owner_review_id;
    returned_id := public.delete_review(owner_id, owner_review_id);
    SELECT COUNT(*) INTO review_count_after_delete FROM public.review WHERE id = owner_review_id;
    SELECT COUNT(*) INTO comment_count_after_delete FROM public.comment WHERE review_id = owner_review_id;
    SELECT EXISTS (SELECT 1 FROM public.get_reviews(owner_id) r WHERE r.review_id = owner_review_id),
           EXISTS (SELECT 1 FROM public.review WHERE id = other_review_id AND member_id = other_id)
    INTO owner_list_has_deleted_review, other_review_present;

    INSERT INTO pg_temp.review_test_results VALUES (
        'D01', 'Delete an owned review',
        format('Returned ID %s, 0 matching rows and owner list entries, comparison review survives', owner_review_id),
        format('Returned ID %s, review rows %s, in owner list %s, comparison review present %s',
            returned_id, review_count_after_delete, owner_list_has_deleted_review, other_review_present),
        returned_id IS NOT DISTINCT FROM owner_review_id AND review_count_after_delete = 0
            AND NOT owner_list_has_deleted_review AND other_review_present
    ), (
        'D04', 'Cascade through a top-level comment, reply and nested reply',
        '3 correctly linked comments before deletion and after rejected attempts, 0 after owner deletion',
        format('Comment IDs %s -> %s -> %s, valid thread rows %s, count %s -> %s -> %s',
            parent_id, reply_id, nested_id, matching_thread_count, comment_count_before,
            comment_count_after_denial, comment_count_after_delete),
        matching_thread_count = 3 AND comment_count_before = 3
            AND comment_count_after_denial = 3 AND comment_count_after_delete = 0
    );

    -- Messages remain available after the temporary result table is rolled back.
    FOR test_result IN SELECT * FROM pg_temp.review_test_results ORDER BY test_id LOOP
        RAISE NOTICE '% % | % | Expected % | Observed %', test_result.test_id,
            CASE WHEN test_result.passed THEN 'PASS' ELSE 'FAIL' END,
            test_result.description, test_result.expected, test_result.observed;
    END LOOP;

    IF (SELECT COUNT(*) FROM pg_temp.review_test_results) <> 17
       OR EXISTS (SELECT 1 FROM pg_temp.review_test_results WHERE NOT passed) THEN
        RAISE EXCEPTION 'Review test suite failed. See the individual results in Messages.';
    END IF;
END;
$review_suite$;

SELECT test_id, CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result,
       description, expected, observed
FROM pg_temp.review_test_results
ORDER BY test_id;

SELECT COUNT(*) AS tests, COUNT(*) FILTER (WHERE passed) AS passed,
       COUNT(*) FILTER (WHERE NOT passed) AS failed
FROM pg_temp.review_test_results;

ROLLBACK;

-- Individual pgAdmin screenshots using the verified results
-- In a fresh tab, execute the main script from BEGIN through the closing
-- $review_suite$; line. Keep that tab open and execute one query below at a
-- time (omit the leading comment marks). The expected and observed columns
-- show the returned data or the exact PostgreSQL error recorded for each test.
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'C01';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'C02';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'C03';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'C04';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'C05';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'R01';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'R02';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'R03';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'U01';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'U02';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'U03';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'U04';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'U05';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'D01';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'D02';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'D03';
-- SELECT * FROM pg_temp.review_test_results WHERE test_id = 'D04';
-- Finish by executing ROLLBACK; in the same tab.
