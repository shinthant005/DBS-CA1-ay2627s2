CREATE OR REPLACE FUNCTION public.get_reviews_by_product(p_product_id INTEGER)
RETURNS TABLE (
    review_id INTEGER,
    product_id INTEGER,
    member_id INTEGER,
    member_username VARCHAR,
    rating SMALLINT,
    review_text TEXT,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
AS $$
    -- Both a missing product and a product with no reviews return zero rows.
    SELECT r.id, r.product_id, r.member_id, m.username, r.rating,
           r.review_text, r.created_at, r.updated_at
    FROM public.review AS r
    JOIN public.member AS m ON m.id = r.member_id
    WHERE r.product_id = p_product_id
    ORDER BY r.updated_at DESC, r.id DESC;
$$;
