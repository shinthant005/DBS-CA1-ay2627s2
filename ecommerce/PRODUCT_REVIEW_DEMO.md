# HydroMax Shop product review demonstration

## Prepare three temporary reviews

Apply `database/06_product_review_function.sql` to the same local PostgreSQL database the Express app uses. This assumes the review and comment tables and their functions are already installed. Use a dedicated pgAdmin Query Tool tab for the setup and cleanup. Run the whole block once and record the three review IDs and both product IDs shown in the results.

```sql
BEGIN;

CREATE TEMP TABLE hydromax_review_demo (
    example TEXT PRIMARY KEY,
    product_id INTEGER NOT NULL,
    review_id INTEGER
);

DO $demo$
DECLARE
    members INTEGER[];
    products INTEGER[];
    empty_thread INTEGER;
    single_thread INTEGER;
    nested_thread INTEGER;
    root_comment INTEGER;
    next_reply INTEGER;
BEGIN
    SELECT ARRAY(
        SELECT m.id FROM public.member AS m
        JOIN public.member_role AS mr ON mr.id = m.role
        WHERE mr.name = 'USER'
        ORDER BY m.id LIMIT 3
    ) INTO members;

    SELECT ARRAY(
        SELECT p.id FROM public.product AS p
        WHERE NOT EXISTS (SELECT 1 FROM public.review AS r WHERE r.product_id = p.id)
        ORDER BY p.id LIMIT 2
    ) INTO products;

    IF cardinality(members) < 3 OR cardinality(products) < 2 THEN
        RAISE EXCEPTION 'The demo needs three USER members and two products without reviews.';
    END IF;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (members[3], products[1], 3, 'Demo review with no comments.')
    RETURNING id INTO empty_thread;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (members[2], products[1], 4, 'Demo review with one comment.')
    RETURNING id INTO single_thread;

    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at)
    VALUES (members[1], products[1], 5, 'Demo review with <b>literal text</b> and nested replies.',
            CURRENT_TIMESTAMP - INTERVAL '5 minutes')
    RETURNING id INTO nested_thread;

    PERFORM public.create_comment(members[3], single_thread, 'This is a separate top-level comment.');
    root_comment := public.create_comment(members[2], nested_thread, 'Temporary parent comment.');
    next_reply := public.create_comment(members[1], nested_thread, 'Reply at level 1.', root_comment);
    next_reply := public.create_comment(members[2], nested_thread, 'Reply at level 2 with <em>literal text</em>.', next_reply);
    PERFORM public.create_comment(members[3], nested_thread, 'Reply at level 3.', next_reply);
    PERFORM public.delete_comment(members[2], root_comment);

    INSERT INTO pg_temp.hydromax_review_demo VALUES
        ('Nested thread', products[1], nested_thread),
        ('Single comment', products[1], single_thread),
        ('Review with no comments', products[1], empty_thread),
        ('Product with no reviews', products[2], NULL);
END;
$demo$;

COMMIT;

SELECT example, product_id, review_id
FROM pg_temp.hydromax_review_demo
ORDER BY example;
```

The review inserts are temporary fixtures for retrieval. The demo uses the production functions to create the comments and soft-delete the parent. The setup commits the fixtures so Express can see them from a separate connection.

## Capture evidence for the Individual Report

1. Run `npm start` from `ecommerce` and use the localhost URL printed by Express. Sign in with your usual account. Open `/product/retrieve/` and click **View Details** for the product identified by the **Nested thread** row. You can also open `/product/retrieve/?productId=<product_id>`.
2. Capture the upper portion of the detail page with the browser URL, product name, description, price, **Write a Review**, and the first review's username, rating, and timestamps. Suggested filename `01-product-review-details.png`.
3. Scroll to **Comments** under that review. Capture **[Deleted comment]** followed by replies at levels 1, 2, and 3, with the visible step in indentation at each level. Include the second review and its separate top-level comment if both fit. The angle-bracket markup should be visible as ordinary text. Suggested filename `02-nested-comment-thread.png`.
4. On the same product, scroll down to **Demo review with no comments.** and capture **No comments yet.** Then open the product ID from **Product with no reviews** and take a separate screenshot showing **There are no reviews for this product yet.** Suggested filenames `03-no-comments.png` and `04-no-reviews.png`.
5. In the same pgAdmin tab, run the query below to show the deleted parent and three preserved descendants. Capture the SQL and its result grid with `parent_comment_id`, `depth`, and `is_deleted` visible. Suggested filename `05-thread-query.png`.

```sql
SELECT c.comment_id, c.parent_comment_id, c.depth, c.is_deleted, c.comment_text
FROM public.get_comments((
    SELECT review_id FROM pg_temp.hydromax_review_demo WHERE example = 'Nested thread'
)) AS c
ORDER BY c.comment_path;
```

6. For test evidence, run `07_product_review_tests.sql`, `03_review_tests.sql`, and `05_comment_tests.sql` after cleanup. In `psql`, use `-v ON_ERROR_STOP=1 -f` with each script and capture its totals row. The review and comment suites also print individual results in pgAdmin's Messages tab. Keep credentials, tokens, and connection configuration out of the screenshots.

## Remove only the demonstration fixtures

In the same pgAdmin tab, run the following. It targets the three captured review IDs. The foreign key cascade removes their comments, including the soft-deleted row.

```sql
DELETE FROM public.review AS r
USING pg_temp.hydromax_review_demo AS demo
WHERE r.id = demo.review_id
RETURNING r.id, r.product_id;

DROP TABLE pg_temp.hydromax_review_demo;
```

If you closed the tab, use the three review IDs you recorded in place of the temporary table. Confirm those rows are the demonstration reviews before deleting by exact ID.
