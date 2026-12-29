CREATE TABLE public.member_role (
    id serial CONSTRAINT member_role_pkey PRIMARY KEY,
    name character varying(25)
);

CREATE TABLE public.member (
    id serial CONSTRAINT member_pkey PRIMARY KEY,
    username character varying(50) NOT NULL CONSTRAINT member_username_key UNIQUE,
    email character varying(50) NOT NULL CONSTRAINT member_email_key UNIQUE,
    dob date NOT NULL,
    password character varying(255) NOT NULL,
    role integer NOT NULL,
    gender character(1) NOT NULL,
    CONSTRAINT fk_member_role_id FOREIGN KEY (role) REFERENCES public.member_role (id)
);

CREATE TABLE public.product (
    id serial CONSTRAINT product_pkey PRIMARY KEY,
    name character varying(255),
    description text,
    unit_price numeric NOT NULL,
    stock_quantity numeric NOT NULL DEFAULT 0,
    country character varying(100),
    product_type character varying(50),
    image_url character varying(255) DEFAULT '/images/product.png',
    manufactured_on timestamp without time zone
);

CREATE TABLE public.sale_order (
    id serial CONSTRAINT sale_order_pkey PRIMARY KEY,
    member_id integer,
    order_datetime timestamp without time zone NOT NULL,
    status character varying(10),
    CONSTRAINT fk_sale_order_member FOREIGN KEY (member_id) REFERENCES public.member (id)
);

CREATE TABLE public.sale_order_item (
    id serial CONSTRAINT sale_order_item_pkey PRIMARY KEY,
    sale_order_id integer NOT NULL,
    product_id integer NOT NULL,
    quantity numeric NOT NULL,
    CONSTRAINT fk_sale_order_item_sale_order
        FOREIGN KEY (sale_order_id) REFERENCES public.sale_order (id),
    CONSTRAINT fk_sale_order_item_product
        FOREIGN KEY (product_id) REFERENCES public.product (id)
);

CREATE TABLE public.review (
    id integer GENERATED ALWAYS AS IDENTITY CONSTRAINT review_pkey PRIMARY KEY,
    member_id integer NOT NULL,
    product_id integer NOT NULL,
    rating smallint NOT NULL,
    review_text text NOT NULL,
    created_at timestamp with time zone NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamp with time zone NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_review_member FOREIGN KEY (member_id) REFERENCES public.member (id),
    CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product (id),
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT chk_review_text CHECK (review_text COLLATE "C" ~ U&'[^[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000\FEFF]'),
    CONSTRAINT uq_member_product_review UNIQUE (member_id, product_id)
);

CREATE TABLE public.comment (
    id integer GENERATED ALWAYS AS IDENTITY CONSTRAINT comment_pkey PRIMARY KEY,
    review_id integer NOT NULL,
    member_id integer NOT NULL,
    parent_comment_id integer,
    comment_text text,
    created_at timestamp with time zone NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at timestamp with time zone,
    CONSTRAINT fk_comment_review
        FOREIGN KEY (review_id) REFERENCES public.review (id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id) REFERENCES public.member (id),
    CONSTRAINT uq_comment_review UNIQUE (id, review_id),
    CONSTRAINT fk_parent_comment
        FOREIGN KEY (parent_comment_id, review_id) REFERENCES public.comment (id, review_id),
    CONSTRAINT chk_comment_parent CHECK (parent_comment_id < id),
    CONSTRAINT chk_comment_text CHECK (
        (deleted_at IS NULL AND comment_text IS NOT NULL AND comment_text COLLATE "C" ~ U&'[^[:space:]\0085\00A0\1680\2000-\200A\2028\2029\202F\205F\3000\FEFF]')
        OR (deleted_at IS NOT NULL AND comment_text IS NULL)
    )
);
