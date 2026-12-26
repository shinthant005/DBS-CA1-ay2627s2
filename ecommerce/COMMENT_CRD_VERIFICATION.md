# HydroMax Shop comment verification

## Test results

The local Express application, PostgreSQL database, and headless Chrome passed **22 of 22 integration checks**. The browser and API checks used two existing `USER` accounts with short-lived test JWTs. Temporary reviews and comments were cleaned up. Before-and-after row counts and content checksums matched across all seven project tables, including the five existing reviews and six existing comments.

The manual fixture setup, empty-thread query, and two-row cleanup were also verified in a transaction that rolled back.

| Integration check | Observed result |
| --- | --- |
| Review creation and duplicate rejection | Created the fixture through the review API. A second review for the same purchase returned HTTP 409. |
| Review retrieval, updating, and update ownership | My Reviews contained the created review. The owner updated it, the product showed the update, and another member received HTTP 404 when trying to update it. |
| Product retrieval | Verified the catalog, product-specific details and reviews, the empty review list, and HTTP 400 and 404 for invalid and missing product IDs. |
| Top-level comment in Chrome | A different member posted under the correct review. The card refreshed and showed **Comment posted.** |
| Comment retrieval and safe rendering | Both read endpoints returned the comment. Chrome showed literal markup in review and comment text without creating HTML elements from it. |
| Whitespace validation in Chrome | The form showed **Comment text cannot be empty.** and retained the input for correction. |
| Reply controls and cancel | The author had no top-level form on their own review. **Reply** opened the editor, **Cancel** closed it, and the discussion data stayed the same. |
| Review author reply | The author posted a reply to another member. The author’s own reply had **Delete** and no **Reply** button when viewed by the author. |
| Nested replies | Posted replies at depths 1, 2, and 3. The API returned the expected parent IDs and path, and Chrome preserved the nesting. |
| Author self-comment and self-reply via API | Both returned HTTP 403, including with a different member ID in the request body. |
| Invalid text via API | Empty, whitespace-only, missing, and non-text values returned HTTP 400. |
| Missing IDs | A nonexistent review, parent, or deletion target returned HTTP 404. |
| Cross-review reply | A parent from a different review returned HTTP 400. |
| Nonowner deletion | Returned HTTP 404 with the database’s combined missing-or-permission message. Supplying the owner’s ID in the body did not change the result. |
| Authentication | Both write routes returned HTTP 401 for absent tokens and HTTP 403 for invalid and expired tokens. |
| Malformed IDs | Invalid types, zero, negatives, fractions, out-of-range IDs, and malformed path segments returned HTTP 400 where applicable. |
| Authenticated identity | A successful creation stored the JWT member as the author despite a different ID in the body. That member could delete the owned leaf. |
| Cancel deletion | Chrome sent zero DELETE requests for the canceled action. The retrieved rows were identical before and after. |
| Confirm parent deletion | Chrome showed **Comment deleted.** and **[Deleted comment]**. All descendants were identical before and after, and their DOM nesting was preserved. The placeholder offered neither mutation action. |
| Deleted parent protection | A direct reply to the deleted parent returned HTTP 409. An owner retry of deletion preserved the original deletion timestamp. |
| Review deletion and cascade | Nonowner deletion returned HTTP 404. The owner deleted the review and its comments, and the comparison review stayed visible. |
| Fixture cleanup | All seven tables matched their pre-test row counts and content checksums. |

| Existing PostgreSQL suite | Passed | Failed |
| --- | ---: | ---: |
| `database/03_review_tests.sql` | 17 | 0 |
| `database/05_comment_tests.sql` | 26 | 0 |
| `database/07_product_review_tests.sql` | 7 | 0 |
| **Total** | **50** | **0** |

## Changed files

| File | Purpose |
| --- | --- |
| `app.js`, `routes/comments.js` | Mount the comment API and run the existing token middleware before both write actions. |
| `controllers/commentController.js` | Validate ID format, use the signed-in member from `req.user.id`, and map expected database errors to HTTP responses. |
| `models/commentModel.js` | Call the existing PostgreSQL write functions with bound parameters and share the comment read query. |
| `models/productModel.js`, `models/reviewModel.js` | Include the numeric comment author ID in the product and discussion reads so the browser can show the right actions. |
| `public/product/retrieve/index.html`, `script.js`, `style.css` | Add comment forms, reply and delete controls, feedback, and per-review refreshes in the existing product page. |
| `COMMENT_CRD_VERIFICATION.md` | Record test results, manual fixtures, screenshot steps, and interview practice. |

## How the code flows

1. **Frontend.** The product page uses the member ID saved at sign-in to choose which actions to display. The browser sends the review ID and comment text, plus a parent ID for a reply, to `POST /api/comment/create`. A confirmed deletion calls `DELETE /api/comment/delete/:commentId`. A successful write reloads the comments for that review through `GET /api/review/retrieve/:reviewId/comments`. The page uses `textContent` for member-written content and attaches each reply using its parent ID.
2. **Express.** Token middleware verifies the bearer token before the controller runs. The controller reads the actor from `req.user.id`, checks ID format, and passes the inputs to the model. Bound SQL parameters keep values separate from SQL, and known PostgreSQL exceptions become user-facing responses.
3. **PostgreSQL.** `public.create_comment(integer, integer, text, integer)` checks the member and review, trims and validates the text, and enforces the author and parent rules. The fourth argument defaults to `NULL` for a top-level comment. `public.delete_comment(integer, integer)` checks ownership, sets the deletion timestamp, and clears the text while keeping the row and parent links. `public.get_comments(integer)` recursively returns the tree in path order, including deleted rows.

## Prepare temporary screenshot fixtures

Use two existing regular accounts you can sign in to, one for **Member A** and one for **Member B**. Use a dedicated pgAdmin Query Tool tab connected to the same database as Express. Replace the two username placeholders below with those accounts’ usernames. Run the block once and keep the tab open for cleanup. The result shows the product ID and both review IDs. It creates only two review rows, with no comments. The reviews are direct fixtures so screenshot setup does not depend on both accounts having bought the same product.

```sql
BEGIN;

CREATE TEMP TABLE hydromax_comment_crd_demo (
    label TEXT PRIMARY KEY,
    review_id INTEGER NOT NULL,
    product_id INTEGER NOT NULL
);

DO $fixture$
DECLARE
    a_username CONSTANT TEXT := 'REPLACE_WITH_MEMBER_A_USERNAME';
    b_username CONSTANT TEXT := 'REPLACE_WITH_MEMBER_B_USERNAME';
    a_id INTEGER;
    b_id INTEGER;
    demo_product_id INTEGER;
    a_review_id INTEGER;
    b_review_id INTEGER;
BEGIN
    SELECT m.id INTO a_id
    FROM public.member AS m
    JOIN public.member_role AS mr ON mr.id = m.role
    WHERE m.username = a_username AND mr.name = 'USER';

    SELECT m.id INTO b_id
    FROM public.member AS m
    JOIN public.member_role AS mr ON mr.id = m.role
    WHERE m.username = b_username AND mr.name = 'USER';

    IF a_id IS NULL OR b_id IS NULL OR a_id = b_id THEN
        RAISE EXCEPTION 'Choose two different existing USER accounts.';
    END IF;

    SELECT p.id INTO demo_product_id
    FROM public.product AS p
    WHERE NOT EXISTS (
        SELECT 1 FROM public.review AS r
        WHERE r.product_id = p.id AND r.member_id IN (a_id, b_id)
    )
    ORDER BY p.id
    LIMIT 1;

    IF demo_product_id IS NULL THEN
        RAISE EXCEPTION 'These accounts need a shared product neither has reviewed.';
    END IF;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (a_id, demo_product_id, 5, 'Comment CRD screenshot review A')
    RETURNING id INTO a_review_id;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (b_id, demo_product_id, 4, 'Comment CRD screenshot review B')
    RETURNING id INTO b_review_id;

    INSERT INTO pg_temp.hydromax_comment_crd_demo VALUES
        ('A', a_review_id, demo_product_id),
        ('B', b_review_id, demo_product_id);
END;
$fixture$;

COMMIT;

SELECT label, review_id, product_id
FROM pg_temp.hydromax_comment_crd_demo
ORDER BY label;
```

## Capture screenshots

Start Express with `npm start` from `ecommerce`. Use the localhost URL printed by Express. Sign in as A and B in separate browser profiles or one regular window and one private window. In both sessions, open `/product/retrieve/?productId=<product_id>` using the fixture query’s product ID. Find **Comment CRD screenshot review A** before following the steps. Keep passwords, authorization headers, and connection configuration outside the frame.

1. **`01-top-level-eligibility.png`**. In B’s session, capture review A’s **Add a comment** form. Include review B’s comment area with its absent form if both fit in the same view. Keep the reviewer names and product URL visible.
2. **`02-comment-validation.png`**. In B’s form under review A, type three spaces and click **Post comment**. Capture **Comment text cannot be empty.** under **Comments**, with B’s name in the navbar.
3. **`03-comment-created.png`**. Replace the whitespace with `Root comment from B with <em>literal markup</em>.` and click **Post comment**. Capture **Comment posted.**, the literal angle brackets, and B’s **Reply** and **Delete** buttons on the new comment. Review B should still show **No comments yet.**
4. **`04-author-reply-form.png`**. In A’s session, reload and click **Reply** on B’s root comment. Capture A’s name, the reply editor with **Post reply** and **Cancel**, and the absence of a top-level form on review A. Click **Cancel** and confirm the editor closes. Open it again and post `Level 1 from A.`
5. **`05-nested-replies.png`**. In B’s session, reload and reply to `Level 1 from A.` with `Level 2 from B.` Then in A’s session, reload and reply to `Level 2 from B.` with `Level 3 from A.` Capture the root and all three progressively indented replies. A’s own replies in this view have **Delete** and no **Reply**.
6. **`06-delete-cancel-dialog.png`** and **`07-delete-canceled.png`**. In B’s session, reload and click **Delete** next to the root comment. Capture the confirmation dialog with a screen capture tool, then select **Cancel**. Capture the root comment still visible above all three replies.
7. **`08-deleted-parent-and-replies.png`**. In B’s session, click **Delete** again on the root and confirm. Capture **Comment deleted.**, **[Deleted comment]**, and all three replies beneath the placeholder. The placeholder has no **Reply** or **Delete** button.
8. **`09-postgresql-thread.png`**. In the setup tab, run the query below and capture the SQL and the four rows in the result grid. The root should be deleted at depth 0, with descendants at depths 1, 2, and 3.

```sql
SELECT c.comment_id, c.parent_comment_id, c.depth, c.is_deleted, c.comment_text
FROM public.get_comments((
    SELECT review_id FROM pg_temp.hydromax_comment_crd_demo WHERE label = 'A'
)) AS c
ORDER BY c.comment_path;
```

For separate test-result screenshots, run each existing SQL suite after cleanup in its own pgAdmin tab. Capture the totals rows showing **17/17**, **26/26**, and **7/7**. Save them as `10-review-sql-tests.png`, `11-comment-sql-tests.png`, and `12-product-review-sql-tests.png`.

## Remove the screenshot fixtures

In the setup tab, run this cleanup. It checks the recorded IDs, product, and fixture text. The review foreign key removes the comments attached to those two rows. The query should return exactly two reviews.

```sql
BEGIN;

DELETE FROM public.review AS r
USING pg_temp.hydromax_comment_crd_demo AS d
WHERE r.id = d.review_id
  AND r.product_id = d.product_id
  AND r.review_text = 'Comment CRD screenshot review ' || d.label
RETURNING r.id, r.product_id, r.review_text;

DROP TABLE pg_temp.hydromax_comment_crd_demo;

COMMIT;
```

If the setup tab was closed, use the two recorded IDs to select and confirm the fixture rows before deleting them by exact ID and fixture text.

## Interview preparation

| Question | Talking point |
| --- | --- |
| How do top-level comments and replies share an endpoint? | Both call `create_comment`. A null parent ID means top-level, and a parent ID means reply. |
| Where is identity established and where is ownership enforced? | Express verifies the JWT and supplies `req.user.id`. PostgreSQL verifies ownership and review participation rules against the stored records. |
| Why does the server validate ID format before querying PostgreSQL? | The API can return HTTP 400 for values that cannot represent a positive PostgreSQL integer. PostgreSQL still determines whether a valid ID exists and can be used. |
| How can a review author participate in their own discussion? | They can reply to active comments written by another member. The function rejects top-level comments and replies to their own comments on that review. |
| How do replies survive parent deletion? | The database clears the parent’s text and sets a deletion timestamp. The row remains available to the recursive query and descendants keep their parent IDs. |
| What prevents a reply to a comment being deleted concurrently? | Creation holds a share lock on the parent while it checks and inserts. Deletion locks the same row before modifying it. |
| How is user-written markup handled in the browser? | The browser places it into text nodes with `textContent`. The integration test confirmed that literal tags did not create DOM elements. |
| How did testing protect existing data? | SQL tests rolled back. Integration tests cleaned up their exact fixture IDs and compared counts and checksums for all project tables. |

## Remaining limits

Each successful mutation refreshes its own review discussion. Changes from another session become visible on the next discussion refresh or page reload. The existing styling stops increasing indentation after depth five while deeper comments retain their parent links. The browser checks used test JWTs with the same signing configuration as Express. The screenshot steps use the regular login screen.
