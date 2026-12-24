-- ST0525 DBS CA1 | HydroMax Shop | Comment database tests
-- Run in a fresh pgAdmin Query Tool tab after applying 01_create_tables.sql,
-- 02_review_functions.sql and 04_comment_functions.sql to the seeded shop database.
-- The Messages tab shows each result. The SELECTs return detail and summary grids.
-- Fixture rows and temporary objects are rolled back. Identity values can be skipped.

BEGIN ISOLATION LEVEL REPEATABLE READ;

CREATE TEMP TABLE comment_test_results (
    test_id TEXT PRIMARY KEY,
    description TEXT NOT NULL,
    expected TEXT NOT NULL,
    observed TEXT NOT NULL,
    passed BOOLEAN NOT NULL
) ON COMMIT DROP;

CREATE FUNCTION pg_temp.expect_comment_error(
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
        -- Roll back any changes made by an unexpectedly successful call.
        RAISE SQLSTATE 'PCA01' USING MESSAGE = 'Call unexpectedly succeeded.';
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE,
                                actual_message = MESSAGE_TEXT;
    END;

    INSERT INTO pg_temp.comment_test_results VALUES (
        test_id, description, 'P0001 | ' || expected_message,
        actual_state || ' | ' || actual_message,
        actual_state = 'P0001' AND actual_message = expected_message
    );
END;
$expect_error$;

DO $comment_suite$
DECLARE
    fixture_members INTEGER[];
    fixture_products INTEGER[];
    review_author_id INTEGER;
    other_member_id INTEGER;
    review_id_under_test INTEGER;
    other_review_id INTEGER;
    root_id INTEGER;
    leaf_id INTEGER;
    reply_id INTEGER;
    nested_id INTEGER;
    deepest_id INTEGER;
    sibling_id INTEGER;
    foreign_parent_id INTEGER;
    late_reply_id INTEGER;
    returned_id INTEGER;
    missing_id CONSTANT INTEGER := 2147483647;
    missing_member_error CONSTANT TEXT := 'Member does not exist.';
    missing_review_error CONSTANT TEXT := 'Review does not exist.';
    empty_text_error CONSTANT TEXT := 'Comment text cannot be empty.';
    delete_error CONSTANT TEXT := 'Comment not found or permission denied.';
    stored_comment public.comment%ROWTYPE;
    actual_ids INTEGER[];
    actual_parents INTEGER[];
    actual_depths INTEGER[];
    actual_paths TEXT[];
    actual_texts TEXT[];
    matching_details BOOLEAN;
    thread_count BIGINT;
    count_before_cascade BIGINT;
    count_after_cascade BIGINT;
    other_comment_survives BOOLEAN;
    original_deletion_time TIMESTAMPTZ;
    test_result RECORD;
BEGIN
    -- Reuse seeded members and products without writing to the original tables.
    -- Create review fixtures directly to keep comment tests independent of purchases.
    SELECT array_agg(f.member_id ORDER BY f.member_id), array_agg(f.product_id ORDER BY f.member_id)
    INTO fixture_members, fixture_products
    FROM (
        SELECT m.id AS member_id, available_product.id AS product_id
        FROM public.member AS m
        JOIN public.member_role AS mr ON mr.id = m.role AND mr.name = 'USER'
        CROSS JOIN LATERAL (
            SELECT p.id
            FROM public.product AS p
            WHERE NOT EXISTS (
                SELECT 1 FROM public.review AS r WHERE r.member_id = m.id AND r.product_id = p.id
            )
            ORDER BY p.id
            LIMIT 1
        ) AS available_product
        ORDER BY m.id
        LIMIT 2
    ) AS f;

    IF COALESCE(cardinality(fixture_members), 0) <> 2 THEN
        RAISE EXCEPTION 'Comment tests require two USER members who each have an unreviewed product.';
    END IF;
    IF EXISTS (SELECT 1 FROM public.member WHERE id = missing_id)
       OR EXISTS (SELECT 1 FROM public.review WHERE id = missing_id)
       OR EXISTS (SELECT 1 FROM public.comment WHERE id = missing_id) THEN
        RAISE EXCEPTION 'The reserved missing ID % exists. Choose an unused ID.', missing_id;
    END IF;

    review_author_id := fixture_members[1];
    other_member_id := fixture_members[2];

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (review_author_id, fixture_products[1], 5, 'Comment suite review')
    RETURNING id INTO review_id_under_test;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (other_member_id, fixture_products[2], 4, 'Comment suite comparison review')
    RETURNING id INTO other_review_id;

    SELECT count(*) INTO thread_count FROM public.get_comments(review_id_under_test);
    INSERT INTO pg_temp.comment_test_results VALUES (
        'R02', 'Retrieve comments for an existing review with no comments', '0 rows',
        format('%s rows', thread_count), thread_count = 0
    );

    root_id := public.create_comment(other_member_id, review_id_under_test, E' \tTop-level comment\n ');
    SELECT * INTO stored_comment FROM public.comment WHERE id = root_id;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'C01', 'Create a top-level comment as another member',
        format('Review %s, member %s, NULL parent, text %L and creation timestamp',
            review_id_under_test, other_member_id, 'Top-level comment'),
        format('ID %s, review %s, member %s, parent %L, text %L, created %s',
            stored_comment.id, stored_comment.review_id, stored_comment.member_id,
            stored_comment.parent_comment_id, stored_comment.comment_text, stored_comment.created_at),
        COALESCE(stored_comment.review_id = review_id_under_test AND stored_comment.member_id = other_member_id
            AND stored_comment.parent_comment_id IS NULL AND stored_comment.comment_text = 'Top-level comment'
            AND stored_comment.created_at IS NOT NULL AND stored_comment.deleted_at IS NULL, FALSE)
    );

    PERFORM pg_temp.expect_comment_error('C02', 'Reject a top-level comment by the review author',
        format('SELECT public.create_comment(%s, %s, %L)', review_author_id, review_id_under_test, 'Valid text'),
        'Review authors cannot post top-level comments on their own reviews.');

    -- Create the later root before the replies so insertion order differs from tree order.
    leaf_id := public.create_comment(other_member_id, review_id_under_test, 'Second top-level comment');
    reply_id := public.create_comment(review_author_id, review_id_under_test, 'Review author reply', root_id);
    SELECT * INTO stored_comment FROM public.comment WHERE id = reply_id;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'C03', 'Allow the review author to reply to another member',
        format('Review %s, member %s, parent %s, text %L', review_id_under_test, review_author_id,
            root_id, 'Review author reply'),
        format('ID %s, review %s, member %s, parent %s, text %L', stored_comment.id,
            stored_comment.review_id, stored_comment.member_id, stored_comment.parent_comment_id, stored_comment.comment_text),
        COALESCE(stored_comment.review_id = review_id_under_test AND stored_comment.member_id = review_author_id
            AND stored_comment.parent_comment_id = root_id AND stored_comment.comment_text = 'Review author reply', FALSE)
    );

    nested_id := public.create_comment(other_member_id, review_id_under_test, 'Nested reply', reply_id);
    deepest_id := public.create_comment(review_author_id, review_id_under_test, 'Reply at depth three', nested_id);
    sibling_id := public.create_comment(other_member_id, review_id_under_test, 'Later sibling reply', root_id);
    SELECT array_agg(c.parent_comment_id ORDER BY c.id) INTO actual_parents
    FROM public.comment AS c
    WHERE c.review_id = review_id_under_test AND c.id IN (nested_id, deepest_id, sibling_id);
    INSERT INTO pg_temp.comment_test_results VALUES (
        'C04', 'Create replies at multiple nested levels and a later sibling',
        format('Parents %s for comments %s', ARRAY[reply_id, nested_id, root_id], ARRAY[nested_id, deepest_id, sibling_id]),
        format('Parents %s', actual_parents),
        actual_parents IS NOT DISTINCT FROM ARRAY[reply_id, nested_id, root_id]
    );

    PERFORM pg_temp.expect_comment_error('C05', 'Reject empty comment text',
        format('SELECT public.create_comment(%s, %s, %L)', other_member_id, review_id_under_test, ''),
        empty_text_error);
    PERFORM pg_temp.expect_comment_error('C06', 'Reject whitespace-only comment text',
        format('SELECT public.create_comment(%s, %s, %L)', other_member_id, review_id_under_test, E' \t\r\n '),
        empty_text_error);
    PERFORM pg_temp.expect_comment_error('C07', 'Reject NULL comment text',
        format('SELECT public.create_comment(%s, %s, NULL)', other_member_id, review_id_under_test),
        empty_text_error);
    PERFORM pg_temp.expect_comment_error('C08', 'Reject a nonexistent member on create',
        format('SELECT public.create_comment(%s, %s, %L)', missing_id, review_id_under_test, 'Valid text'),
        missing_member_error);
    PERFORM pg_temp.expect_comment_error('C09', 'Reject a nonexistent review on create',
        format('SELECT public.create_comment(%s, %s, %L)', other_member_id, missing_id, 'Valid text'),
        missing_review_error);
    PERFORM pg_temp.expect_comment_error('C10', 'Reject a nonexistent parent comment',
        format('SELECT public.create_comment(%s, %s, %L, %s)', other_member_id, review_id_under_test, 'Valid text', missing_id),
        'Parent comment does not exist.');

    foreign_parent_id := public.create_comment(review_author_id, other_review_id, 'Comparison review comment');
    PERFORM pg_temp.expect_comment_error('C11', 'Reject a reply to a parent in another review',
        format('SELECT public.create_comment(%s, %s, %L, %s)', other_member_id, review_id_under_test, 'Valid text', foreign_parent_id),
        'Parent comment belongs to a different review.');
    PERFORM pg_temp.expect_comment_error('C12', 'Reject a review author replying to their own comment',
        format('SELECT public.create_comment(%s, %s, %L, %s)', review_author_id, review_id_under_test, 'Valid text', reply_id),
        'Review authors can only reply to other members on their own reviews.');

    SELECT array_agg(g.comment_id ORDER BY g.ordinality),
           array_agg(g.depth ORDER BY g.ordinality),
           array_agg(array_to_string(g.comment_path, '/') ORDER BY g.ordinality),
           bool_and(COALESCE(c.review_id = review_id_under_test AND g.author_username = m.username
               AND g.parent_comment_id IS NOT DISTINCT FROM c.parent_comment_id
               AND g.comment_text = c.comment_text AND g.created_at = c.created_at
               AND g.deleted_at IS NULL AND NOT g.is_deleted, FALSE))
    INTO actual_ids, actual_depths, actual_paths, matching_details
    FROM public.get_comments(review_id_under_test) WITH ORDINALITY AS g
    LEFT JOIN public.comment AS c ON c.id = g.comment_id
    LEFT JOIN public.member AS m ON m.id = c.member_id;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'R01', 'Retrieve the complete hierarchy in depth-first order with author and timestamps',
        format('IDs %s, depths {0,1,2,3,1,0}, paths through each parent and matching row details',
            ARRAY[root_id, reply_id, nested_id, deepest_id, sibling_id, leaf_id]),
        format('IDs %s, depths %s, paths %s, row details match %s', actual_ids, actual_depths, actual_paths, matching_details),
        actual_ids IS NOT DISTINCT FROM ARRAY[root_id, reply_id, nested_id, deepest_id, sibling_id, leaf_id]
            AND actual_depths IS NOT DISTINCT FROM ARRAY[0, 1, 2, 3, 1, 0]
            AND actual_paths IS NOT DISTINCT FROM ARRAY[
                root_id::TEXT, format('%s/%s', root_id, reply_id), format('%s/%s/%s', root_id, reply_id, nested_id),
                format('%s/%s/%s/%s', root_id, reply_id, nested_id, deepest_id),
                format('%s/%s', root_id, sibling_id), leaf_id::TEXT
            ]
            AND COALESCE(matching_details, FALSE)
    );
    PERFORM pg_temp.expect_comment_error('R03', 'Reject retrieval for a nonexistent review',
        format('SELECT * FROM public.get_comments(%s)', missing_id), missing_review_error);

    PERFORM pg_temp.expect_comment_error('D02', 'Reject another member deleting the parent',
        format('SELECT public.delete_comment(%s, %s)', review_author_id, root_id), delete_error);
    PERFORM pg_temp.expect_comment_error('D06', 'Reject deletion of a nonexistent comment',
        format('SELECT public.delete_comment(%s, %s)', other_member_id, missing_id), delete_error);
    PERFORM pg_temp.expect_comment_error('D08', 'Reject deletion by a nonexistent member',
        format('SELECT public.delete_comment(%s, %s)', missing_id, root_id), missing_member_error);

    returned_id := public.delete_comment(other_member_id, leaf_id);
    SELECT * INTO stored_comment FROM public.comment WHERE id = leaf_id;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'D01', 'Soft-delete an owned leaf comment',
        format('Returned and stored ID %s, NULL text and a deletion timestamp', leaf_id),
        format('Returned ID %s, stored ID %s, text %L, deleted %s', returned_id, stored_comment.id,
            stored_comment.comment_text, stored_comment.deleted_at),
        returned_id IS NOT DISTINCT FROM leaf_id AND stored_comment.id IS NOT DISTINCT FROM leaf_id
            AND stored_comment.comment_text IS NULL AND stored_comment.deleted_at IS NOT NULL
    );

    returned_id := public.delete_comment(other_member_id, root_id);
    SELECT * INTO stored_comment FROM public.comment WHERE id = root_id;
    original_deletion_time := stored_comment.deleted_at;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'D03', 'Soft-delete an owned parent comment',
        format('Returned and stored ID %s, NULL text and a deletion timestamp', root_id),
        format('Returned ID %s, stored ID %s, text %L, deleted %s', returned_id, stored_comment.id,
            stored_comment.comment_text, stored_comment.deleted_at),
        returned_id IS NOT DISTINCT FROM root_id AND stored_comment.id IS NOT DISTINCT FROM root_id
            AND stored_comment.comment_text IS NULL AND stored_comment.deleted_at IS NOT NULL
    );

    SELECT array_agg(g.comment_id ORDER BY g.ordinality),
           array_agg(g.parent_comment_id ORDER BY g.ordinality),
           array_agg(g.comment_text ORDER BY g.ordinality)
    INTO actual_ids, actual_parents, actual_texts
    FROM public.get_comments(review_id_under_test) WITH ORDINALITY AS g
    WHERE g.comment_path[1] = root_id AND g.depth > 0 AND NOT g.is_deleted;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'D04', 'Preserve other members'' replies and the rest of the thread after parent deletion',
        format('Active reply IDs %s retain parents %s and their original text',
            ARRAY[reply_id, nested_id, deepest_id, sibling_id], ARRAY[root_id, reply_id, nested_id, root_id]),
        format('IDs %s, parents %s, text %s', actual_ids, actual_parents, actual_texts),
        actual_ids IS NOT DISTINCT FROM ARRAY[reply_id, nested_id, deepest_id, sibling_id]
            AND actual_parents IS NOT DISTINCT FROM ARRAY[root_id, reply_id, nested_id, root_id]
            AND actual_texts IS NOT DISTINCT FROM ARRAY['Review author reply', 'Nested reply',
                'Reply at depth three', 'Later sibling reply']
    );

    SELECT count(*), array_agg(g.comment_id ORDER BY g.ordinality) FILTER (WHERE g.is_deleted),
           bool_and(CASE WHEN g.is_deleted
               THEN g.comment_text IS NULL AND g.deleted_at = c.deleted_at AND g.deleted_at IS NOT NULL
               ELSE g.comment_text IS NOT NULL AND g.deleted_at IS NULL
           END)
    INTO thread_count, actual_ids, matching_details
    FROM public.get_comments(review_id_under_test) WITH ORDINALITY AS g
    JOIN public.comment AS c ON c.id = g.comment_id;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'R04', 'Retrieve soft-deleted parents and leaves as placeholders with deletion metadata',
        format('6 rows, deleted IDs %s and consistent text and timestamps', ARRAY[root_id, leaf_id]),
        format('%s rows, deleted IDs %s, metadata valid %s', thread_count, actual_ids, matching_details),
        thread_count = 6 AND actual_ids IS NOT DISTINCT FROM ARRAY[root_id, leaf_id]
            AND COALESCE(matching_details, FALSE)
    );

    PERFORM pg_temp.expect_comment_error('C13', 'Reject a new direct reply to a deleted parent',
        format('SELECT public.create_comment(%s, %s, %L, %s)', review_author_id, review_id_under_test, 'Valid text', root_id),
        'Cannot reply directly to a deleted comment.');
    late_reply_id := public.create_comment(other_member_id, review_id_under_test, 'Reply after parent deletion', reply_id);
    SELECT g.comment_path INTO actual_ids
    FROM public.get_comments(review_id_under_test) AS g
    WHERE g.comment_id = late_reply_id AND NOT g.is_deleted;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'C14', 'Allow new replies to an active descendant of a deleted parent',
        format('Path %s', ARRAY[root_id, reply_id, late_reply_id]), format('Path %s', actual_ids),
        actual_ids IS NOT DISTINCT FROM ARRAY[root_id, reply_id, late_reply_id]
    );

    returned_id := public.delete_comment(other_member_id, root_id);
    SELECT * INTO stored_comment FROM public.comment WHERE id = root_id;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'D05', 'Repeat an owned deletion without changing the original timestamp',
        format('Returned ID %s, original timestamp %s', root_id, original_deletion_time),
        format('Returned ID %s, deletion timestamp %s', returned_id, stored_comment.deleted_at),
        returned_id IS NOT DISTINCT FROM root_id AND original_deletion_time IS NOT NULL
            AND stored_comment.deleted_at IS NOT DISTINCT FROM original_deletion_time
    );

    SELECT count(*) INTO count_before_cascade FROM public.comment WHERE review_id = review_id_under_test;
    returned_id := public.delete_review(review_author_id, review_id_under_test);
    SELECT count(*) INTO count_after_cascade FROM public.comment WHERE review_id = review_id_under_test;
    SELECT EXISTS (
        SELECT 1 FROM public.comment WHERE id = foreign_parent_id AND review_id = other_review_id AND deleted_at IS NULL
    ) INTO other_comment_survives;
    INSERT INTO pg_temp.comment_test_results VALUES (
        'D07', 'Cascade review deletion through active and soft-deleted comments at every depth',
        format('Deleted review ID %s, 7 comments before and 0 after, comparison comment survives', review_id_under_test),
        format('Returned review ID %s, comments %s to %s, comparison survives %s',
            returned_id, count_before_cascade, count_after_cascade, other_comment_survives),
        returned_id IS NOT DISTINCT FROM review_id_under_test AND count_before_cascade = 7
            AND count_after_cascade = 0 AND other_comment_survives
            AND NOT EXISTS (SELECT 1 FROM public.review WHERE id = review_id_under_test)
    );

    FOR test_result IN SELECT * FROM pg_temp.comment_test_results ORDER BY test_id LOOP
        RAISE NOTICE '% % | % | Expected % | Observed %', test_result.test_id,
            CASE WHEN test_result.passed THEN 'PASS' ELSE 'FAIL' END,
            test_result.description, test_result.expected, test_result.observed;
    END LOOP;

    IF (SELECT count(*) FROM pg_temp.comment_test_results) <> 26
       OR EXISTS (SELECT 1 FROM pg_temp.comment_test_results WHERE NOT passed) THEN
        RAISE EXCEPTION 'Comment test suite failed. See the individual results in Messages.';
    END IF;
END;
$comment_suite$;

SELECT test_id, CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS result,
       description, expected, observed
FROM pg_temp.comment_test_results
ORDER BY test_id;

SELECT count(*) AS tests, count(*) FILTER (WHERE passed) AS passed,
       count(*) FILTER (WHERE NOT passed) AS failed
FROM pg_temp.comment_test_results;

ROLLBACK;

-- For pgAdmin screenshots, select and execute BEGIN through $comment_suite$;
-- first. Then select and execute either SELECT above on its own. For a specific
-- case, run the query below (without the comment marks) in the same tab.
-- SELECT * FROM pg_temp.comment_test_results WHERE test_id = 'R01';
-- Execute ROLLBACK; on its own when finished.
