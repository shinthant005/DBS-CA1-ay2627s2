BEGIN;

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

CREATE OR REPLACE FUNCTION public.get_comments(p_review_id INTEGER)
RETURNS TABLE (
    comment_id INTEGER,
    author_username VARCHAR,
    parent_comment_id INTEGER,
    comment_text TEXT,
    created_at TIMESTAMPTZ,
    deleted_at TIMESTAMPTZ,
    is_deleted BOOLEAN,
    depth INTEGER,
    comment_path INTEGER[]
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.review AS r WHERE r.id = p_review_id) THEN
        RAISE EXCEPTION 'Review does not exist.';
    END IF;

    -- Keep deleted rows in the tree so their descendants retain their paths.
    RETURN QUERY
    WITH RECURSIVE thread AS (
        SELECT c.id, c.member_id, c.parent_comment_id, c.comment_text,
               c.created_at, c.deleted_at, ARRAY[c.id] AS path
        FROM public.comment AS c
        WHERE c.review_id = p_review_id AND c.parent_comment_id IS NULL

        UNION ALL

        SELECT c.id, c.member_id, c.parent_comment_id, c.comment_text,
               c.created_at, c.deleted_at, t.path || c.id
        FROM thread AS t
        JOIN public.comment AS c ON c.parent_comment_id = t.id
        WHERE c.review_id = p_review_id
    )
    SELECT t.id, m.username, t.parent_comment_id, t.comment_text, t.created_at,
           t.deleted_at, t.deleted_at IS NOT NULL, cardinality(t.path) - 1, t.path
    FROM thread AS t
    JOIN public.member AS m ON m.id = t.member_id
    ORDER BY t.path;
END;
$$;

CREATE OR REPLACE FUNCTION public.delete_comment(
    p_member_id INTEGER,
    p_comment_id INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted_at TIMESTAMPTZ;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.member AS m WHERE m.id = p_member_id) THEN
        RAISE EXCEPTION 'Member does not exist.';
    END IF;

    SELECT c.deleted_at INTO v_deleted_at
    FROM public.comment AS c
    WHERE c.id = p_comment_id AND c.member_id = p_member_id
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Comment not found or permission denied.';
    END IF;

    -- Keep the same placeholder for parents and leaves. A repeated owner
    -- deletion returns the ID without changing the original deletion time.
    IF v_deleted_at IS NULL THEN
        UPDATE public.comment
        SET comment_text = NULL, deleted_at = clock_timestamp()
        WHERE id = p_comment_id;
    END IF;

    RETURN p_comment_id;
END;
$$;

COMMIT;
