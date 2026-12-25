const { query } = require("../config/database");

const getAllProducts = async () => {
  const result = await query("SELECT * FROM public.product ORDER BY id");
  return result.rows;
};

const getProductById = async (id) => {
  const result = await query("SELECT * FROM public.product WHERE id = $1", [id]);
  return result.rows[0];
};

const getProductWithReviews = async (id) => {
  // Aggregate in one statement so the product and its discussions share a snapshot.
  const result = await query(
    `SELECT p.*,
            COALESCE((
              SELECT json_agg(review ORDER BY review.updated_at DESC, review.id DESC)
              FROM (
                SELECT r.review_id AS id, r.product_id, r.member_id, r.member_username,
                       r.rating, r.review_text, r.created_at, r.updated_at,
                       COALESCE((
                         SELECT json_agg(c ORDER BY c.comment_path)
                         FROM public.get_comments(r.review_id) AS c
                       ), '[]'::json) AS comments
                FROM public.get_reviews_by_product($1::integer) AS r
              ) AS review
            ), '[]'::json) AS reviews
     FROM public.product AS p
     WHERE p.id = $1::integer`,
    [id]
  );
  if (!result.rows.length) return { product: undefined, reviews: [] };

  const { reviews, ...product } = result.rows[0];
  return { product, reviews };
};

module.exports = { getAllProducts, getProductById, getProductWithReviews };
