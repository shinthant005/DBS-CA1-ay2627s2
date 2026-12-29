-- Run after installing the current schema and functions or applying migration 10.
-- The transaction rolls back fixtures. Run on a copy to preserve identity sequence values.
BEGIN ISOLATION LEVEL REPEATABLE READ;

CREATE TEMP TABLE validation_test_results (
    test_name TEXT PRIMARY KEY,
    passed BOOLEAN NOT NULL,
    observed TEXT
);

CREATE FUNCTION pg_temp.expect_validation_error(
    p_test TEXT, p_sql TEXT, p_state TEXT, p_constraint TEXT, p_message TEXT
)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    actual_state TEXT;
    actual_constraint TEXT;
    actual_message TEXT;
BEGIN
    BEGIN
        EXECUTE p_sql;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE,
            actual_constraint = CONSTRAINT_NAME, actual_message = MESSAGE_TEXT;
    END;

    INSERT INTO pg_temp.validation_test_results VALUES (
        p_test,
        actual_state IS NOT DISTINCT FROM p_state
            AND (p_constraint IS NULL OR actual_constraint = p_constraint)
            AND (p_message IS NULL OR actual_message = p_message),
        COALESCE(NULLIF(concat_ws(' ', actual_state, NULLIF(actual_constraint, ''), actual_message), ''),
            'statement succeeded')
    );
END;
$$;

DO $tests$
DECLARE
    owner_id INTEGER;
    product_id_under_test INTEGER;
    commenter_id INTEGER;
    other_product_id INTEGER;
    review_id_under_test INTEGER;
    other_review_id INTEGER;
    root_id INTEGER;
    reply_id INTEGER;
    nested_id INTEGER;
    other_comment_id INTEGER;
    blank_case RECORD;
    padded_text CONSTANT TEXT := U&'\00A0' || E'\tFirst line\nSecond line\t' || U&'\2007';
    expected_text CONSTANT TEXT := E'First line\nSecond line';
BEGIN
    SELECT o.member_id, i.product_id INTO owner_id, product_id_under_test
    FROM public.sale_order AS o
    JOIN public.sale_order_item AS i ON i.sale_order_id = o.id
    WHERE o.status = 'COMPLETED'
      AND o.member_id IS NOT NULL
      AND NOT EXISTS (
          SELECT FROM public.review AS r
          WHERE r.member_id = o.member_id AND r.product_id = i.product_id
      )
    ORDER BY o.member_id, i.product_id
    LIMIT 1;

    SELECT m.id INTO commenter_id FROM public.member AS m
    WHERE m.id <> owner_id ORDER BY m.id LIMIT 1;

    SELECT p.id INTO other_product_id FROM public.product AS p
    WHERE p.id <> product_id_under_test
      AND NOT EXISTS (
          SELECT FROM public.review AS r WHERE r.member_id = owner_id AND r.product_id = p.id
      )
    ORDER BY p.id LIMIT 1;

    IF owner_id IS NULL OR commenter_id IS NULL OR other_product_id IS NULL THEN
        RAISE EXCEPTION 'Validation tests require an unreviewed completed purchase, a second member and another unreviewed product.';
    END IF;

    review_id_under_test := public.create_review(owner_id, product_id_under_test, 4, padded_text);
    INSERT INTO pg_temp.validation_test_results
    SELECT 'create_review trims only surrounding whitespace', r.review_text = expected_text, NULL
    FROM public.review AS r WHERE r.id = review_id_under_test;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (owner_id, other_product_id, 4, 'Separate review fixture') RETURNING id INTO other_review_id;

    FOR blank_case IN
        SELECT * FROM (VALUES ('empty', ''), ('spaces', '   '), ('tabs', E'\t\t'),
            ('line breaks', E'\r\n'), ('mixed ASCII', E' \t\r\n\013\f '),
            ('Unicode', U&'\0085\00A0\2007\2028\3000\FEFF')) AS cases(label, input)
    LOOP
        PERFORM pg_temp.expect_validation_error('create_review rejects ' || blank_case.label,
            format('SELECT public.create_review(%s, %s, 4, %L)', owner_id, product_id_under_test, blank_case.input),
            'P0001', NULL, 'Review text cannot be empty.');
        PERFORM pg_temp.expect_validation_error('update_review rejects ' || blank_case.label,
            format('SELECT public.update_review(%s, %s, 4, %L)', owner_id, review_id_under_test, blank_case.input),
            'P0001', NULL, 'Review text cannot be empty.');
        PERFORM pg_temp.expect_validation_error('review check rejects ' || blank_case.label,
            format('UPDATE public.review SET review_text = %L WHERE id = %s', blank_case.input, review_id_under_test),
            '23514', 'chk_review_text', NULL);
        PERFORM pg_temp.expect_validation_error('create_comment rejects ' || blank_case.label,
            format('SELECT public.create_comment(%s, %s, %L)', commenter_id, review_id_under_test, blank_case.input),
            'P0001', NULL, 'Comment text cannot be empty.');
        PERFORM pg_temp.expect_validation_error('comment check rejects ' || blank_case.label,
            format('INSERT INTO public.comment (review_id, member_id, comment_text) VALUES (%s, %s, %L)',
                review_id_under_test, commenter_id, blank_case.input),
            '23514', 'chk_comment_text', NULL);
    END LOOP;

    PERFORM public.update_review(owner_id, review_id_under_test, 5, U&'\00A0' || expected_text || E' again\t');
    INSERT INTO pg_temp.validation_test_results
    SELECT 'update_review trims only surrounding whitespace', r.review_text = expected_text || ' again', NULL
    FROM public.review AS r WHERE r.id = review_id_under_test;

    root_id := public.create_comment(commenter_id, review_id_under_test, padded_text);
    reply_id := public.create_comment(owner_id, review_id_under_test, 'Reply', root_id);
    nested_id := public.create_comment(commenter_id, review_id_under_test, 'Nested reply', reply_id);
    other_comment_id := public.create_comment(commenter_id, other_review_id, 'Different review');

    INSERT INTO pg_temp.validation_test_results
    SELECT 'create_comment trims only surrounding whitespace', c.comment_text = expected_text, NULL
    FROM public.comment AS c WHERE c.id = root_id;

    PERFORM pg_temp.expect_validation_error('direct self-parent rejected',
        format('UPDATE public.comment SET parent_comment_id = id WHERE id = %s', root_id),
        '23514', 'chk_comment_parent', NULL);
    PERFORM pg_temp.expect_validation_error('direct two-comment cycle rejected',
        format('UPDATE public.comment SET parent_comment_id = %s WHERE id = %s', reply_id, root_id),
        '23514', 'chk_comment_parent', NULL);
    PERFORM pg_temp.expect_validation_error('direct three-comment cycle rejected',
        format('UPDATE public.comment SET parent_comment_id = %s WHERE id = %s', nested_id, root_id),
        '23514', 'chk_comment_parent', NULL);
    PERFORM pg_temp.expect_validation_error('older parent in another review rejected',
        format('UPDATE public.comment SET parent_comment_id = %s WHERE id = %s', root_id, other_comment_id),
        '23503', 'fk_parent_comment', NULL);

    UPDATE public.comment SET parent_comment_id = root_id WHERE id = nested_id;
    INSERT INTO pg_temp.validation_test_results
    SELECT 'direct reparenting to an older same-review comment works',
        EXISTS (SELECT FROM public.get_comments(review_id_under_test) AS g
            WHERE g.comment_id = nested_id AND g.comment_path = ARRAY[root_id, nested_id]),
        NULL;
    UPDATE public.comment SET parent_comment_id = reply_id WHERE id = nested_id;

    PERFORM public.delete_comment(commenter_id, root_id);
    INSERT INTO pg_temp.validation_test_results
    SELECT 'soft deletion preserves the full path', count(*) = 3
        AND count(*) FILTER (WHERE is_deleted AND comment_id = root_id AND comment_text IS NULL) = 1
        AND count(*) FILTER (WHERE NOT is_deleted AND comment_id = nested_id
            AND comment_path = ARRAY[root_id, reply_id, nested_id]) = 1, NULL
    FROM public.get_comments(review_id_under_test);

    PERFORM public.delete_review(owner_id, review_id_under_test);
    INSERT INTO pg_temp.validation_test_results
    SELECT 'cascade removes the thread and preserves other reviews',
        NOT EXISTS (SELECT FROM public.comment WHERE review_id = review_id_under_test)
        AND EXISTS (SELECT FROM public.comment WHERE id = other_comment_id),
        NULL;
END;
$tests$;

SELECT test_name, passed, observed FROM pg_temp.validation_test_results ORDER BY test_name;
SELECT count(*) AS total, count(*) FILTER (WHERE passed) AS passed,
       count(*) FILTER (WHERE NOT passed) AS failed
FROM pg_temp.validation_test_results;

DO $verify$
BEGIN
    IF (SELECT count(*) FROM pg_temp.validation_test_results) <> 40
       OR EXISTS (SELECT FROM pg_temp.validation_test_results WHERE NOT passed) THEN
        RAISE EXCEPTION 'Validation regression suite failed. See validation_test_results.';
    END IF;
END;
$verify$;

ROLLBACK;
