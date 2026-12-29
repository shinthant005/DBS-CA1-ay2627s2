-- Existing database migration. Run once after the original review and comment installation.
-- A new installation uses the current 01, 02, 04, 06 and 08 scripts and already has these definitions.
-- PostgreSQL validates every existing row and rolls back the migration if a check fails.
-- Parent IDs must be smaller than reply IDs. The comment identity sequence assigns IDs
-- in increasing order. A reply is inserted only after its parent is available.
BEGIN;

ALTER TABLE public.review
    DROP CONSTRAINT chk_review_text,
    ADD CONSTRAINT chk_review_text
        CHECK (review_text COLLATE "C" ~ U&'[^[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000\FEFF]');

ALTER TABLE public.comment
    DROP CONSTRAINT chk_comment_parent,
    DROP CONSTRAINT chk_comment_text,
    ADD CONSTRAINT chk_comment_parent CHECK (parent_comment_id < id),
    ADD CONSTRAINT chk_comment_text
        CHECK (
            (deleted_at IS NULL
             AND comment_text IS NOT NULL
             AND comment_text COLLATE "C" ~ U&'[^[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000\FEFF]')
            OR
            (deleted_at IS NOT NULL
             AND comment_text IS NULL)
        );

CREATE OR REPLACE FUNCTION public.create_review(
    p_member_id INTEGER,
    p_product_id INTEGER,
    p_rating INTEGER,
    p_review_text TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_review_id INTEGER;
    v_review_text TEXT;
    v_whitespace CONSTANT TEXT := U&'[[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000\FEFF]';
BEGIN
    -- Validate member
    IF NOT EXISTS (
        SELECT 1
        FROM public.member
        WHERE id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Member does not exist.';
    END IF;

    -- Validate product
    IF NOT EXISTS (
        SELECT 1
        FROM public.product
        WHERE id = p_product_id
    ) THEN
        RAISE EXCEPTION 'Product does not exist.';
    END IF;

    -- Validate rating
    IF p_rating IS NULL
       OR p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be between 1 and 5.';
    END IF;

    -- Validate review text
    v_review_text := regexp_replace(
        p_review_text COLLATE "C", '^' || v_whitespace || '+|' || v_whitespace || '+$', '', 'g'
    );
    IF v_review_text IS NULL OR v_review_text = '' THEN
        RAISE EXCEPTION 'Review text cannot be empty.';
    END IF;

    -- Check completed purchase
    IF NOT EXISTS (
        SELECT 1
        FROM public.sale_order so
        JOIN public.sale_order_item soi
            ON so.id = soi.sale_order_id
        WHERE so.member_id = p_member_id
          AND soi.product_id = p_product_id
          AND so.status = 'COMPLETED'
    ) THEN
        RAISE EXCEPTION
            'You can only review products from completed orders.';
    END IF;

    -- Prevent duplicate reviews
    INSERT INTO public.review (
        member_id,
        product_id,
        rating,
        review_text
    )
    VALUES (
        p_member_id,
        p_product_id,
        p_rating,
        v_review_text
    )
    ON CONFLICT (member_id, product_id)
    DO NOTHING
    RETURNING id INTO v_review_id;

    IF v_review_id IS NULL THEN
        RAISE EXCEPTION
            'You have already reviewed this product.';
    END IF;

    RETURN v_review_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_review(
    p_member_id INTEGER,
    p_review_id INTEGER,
    p_rating INTEGER,
    p_review_text TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_review_id INTEGER;
    v_review_text TEXT;
    v_whitespace CONSTANT TEXT := U&'[[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000\FEFF]';
BEGIN
    IF p_rating IS NULL
       OR p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION
            'Rating must be between 1 and 5.';
    END IF;

    v_review_text := regexp_replace(
        p_review_text COLLATE "C", '^' || v_whitespace || '+|' || v_whitespace || '+$', '', 'g'
    );
    IF v_review_text IS NULL OR v_review_text = '' THEN
        RAISE EXCEPTION
            'Review text cannot be empty.';
    END IF;

    UPDATE public.review
    SET
        rating = p_rating,
        review_text = v_review_text,
        updated_at = CURRENT_TIMESTAMP
    WHERE id = p_review_id
      AND member_id = p_member_id
    RETURNING id INTO v_review_id;

    IF v_review_id IS NULL THEN
        RAISE EXCEPTION
            'Review not found or permission denied.';
    END IF;

    RETURN v_review_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_comment(
    p_member_id INTEGER,
    p_review_id INTEGER,
    p_comment_text TEXT,
    p_parent_comment_id INTEGER DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_review_author_id INTEGER;
    v_parent public.comment%ROWTYPE;
    v_comment_text TEXT;
    v_comment_id INTEGER;
    v_whitespace CONSTANT TEXT := U&'[[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000\FEFF]';
BEGIN
    PERFORM 1 FROM public.member AS m WHERE m.id = p_member_id FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member does not exist.';
    END IF;

    SELECT r.member_id INTO v_review_author_id
    FROM public.review AS r
    WHERE r.id = p_review_id
    FOR KEY SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review does not exist.';
    END IF;

    v_comment_text := regexp_replace(
        p_comment_text COLLATE "C", '^' || v_whitespace || '+|' || v_whitespace || '+$', '', 'g'
    );
    IF v_comment_text IS NULL OR v_comment_text = '' THEN
        RAISE EXCEPTION 'Comment text cannot be empty.';
    END IF;

    IF p_parent_comment_id IS NULL THEN
        IF p_member_id = v_review_author_id THEN
            RAISE EXCEPTION 'Review authors cannot post top-level comments on their own reviews.';
        END IF;
    ELSE
        -- Prevent the parent from being soft-deleted between validation and insertion.
        SELECT c.* INTO v_parent
        FROM public.comment AS c
        WHERE c.id = p_parent_comment_id
        FOR SHARE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Parent comment does not exist.';
        END IF;
        IF v_parent.review_id <> p_review_id THEN
            RAISE EXCEPTION 'Parent comment belongs to a different review.';
        END IF;
        IF v_parent.deleted_at IS NOT NULL THEN
            RAISE EXCEPTION 'Cannot reply directly to a deleted comment.';
        END IF;
        IF p_member_id = v_review_author_id AND v_parent.member_id = p_member_id THEN
            RAISE EXCEPTION 'Review authors can only reply to other members on their own reviews.';
        END IF;
    END IF;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, v_comment_text)
    RETURNING id INTO v_comment_id;

    RETURN v_comment_id;
END;
$$;

COMMIT;
