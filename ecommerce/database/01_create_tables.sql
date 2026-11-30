
BEGIN;

-- Review entity
CREATE TABLE public.review (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    member_id INTEGER NOT NULL,
    product_id INTEGER NOT NULL,
    rating SMALLINT NOT NULL,
    review_text TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_review_member
        FOREIGN KEY (member_id)
        REFERENCES public.member(id),

    CONSTRAINT fk_review_product
        FOREIGN KEY (product_id)
        REFERENCES public.product(id),

    CONSTRAINT chk_review_rating
        CHECK (rating BETWEEN 1 AND 5),

    CONSTRAINT chk_review_text
        CHECK (LENGTH(TRIM(review_text)) > 0),

    CONSTRAINT uq_member_product_review
        UNIQUE (member_id, product_id)
);

-- Comment entity
CREATE TABLE public.comment (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    review_id INTEGER NOT NULL,
    member_id INTEGER NOT NULL,
    parent_comment_id INTEGER,
    comment_text TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,

    CONSTRAINT fk_comment_review
        FOREIGN KEY (review_id)
        REFERENCES public.review(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_comment_member
        FOREIGN KEY (member_id)
        REFERENCES public.member(id),

    CONSTRAINT uq_comment_review
        UNIQUE (id, review_id),

    CONSTRAINT fk_parent_comment
        FOREIGN KEY (parent_comment_id, review_id)
        REFERENCES public.comment(id, review_id),

    CONSTRAINT chk_comment_parent
        CHECK (parent_comment_id <> id),

    CONSTRAINT chk_comment_text
        CHECK (
            (deleted_at IS NULL
             AND comment_text IS NOT NULL
             AND LENGTH(TRIM(comment_text)) > 0)
            OR
            (deleted_at IS NOT NULL
             AND comment_text IS NULL)
        )
);

-- Indexes for frequently queried columns
CREATE INDEX idx_review_product
ON public.review(product_id);

CREATE INDEX idx_comment_review
ON public.comment(review_id);

CREATE INDEX idx_comment_member
ON public.comment(member_id);

CREATE INDEX idx_comment_parent
ON public.comment(parent_comment_id);

COMMIT;
