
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


/* Create get_reviews */
CREATE OR REPLACE FUNCTION public.get_reviews(
    p_member_id INTEGER
)
RETURNS TABLE (
    review_id INTEGER,
    product_id INTEGER,
    product_name VARCHAR,
    rating SMALLINT,
    review_text TEXT,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.member
        WHERE id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Member does not exist.';
    END IF;

    RETURN QUERY
    SELECT
        r.id,
        r.product_id,
        p.name,
        r.rating,
        r.review_text,
        r.created_at,
        r.updated_at
    FROM public.review r
    JOIN public.product p
        ON r.product_id = p.id
    WHERE r.member_id = p_member_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;

/* Create update_review */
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

/* Create delete_review */
CREATE OR REPLACE FUNCTION public.delete_review(
    p_member_id INTEGER,
    p_review_id INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_review_id INTEGER;
BEGIN
    DELETE FROM public.review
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
