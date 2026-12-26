const { query } = require("../config/database");
const { commentThreadSql } = require("./commentModel");

const createReview = async (memberId, productId, rating, reviewText) => {
  const result = await query(
    "SELECT public.create_review($1::integer, $2::integer, $3::integer, $4::text) AS review_id",
    [memberId, productId, rating, reviewText]
  );
  return result.rows[0].reviewId;
};

const getReviews = async (memberId) => {
  // Return timestamps as ISO strings so the shared key mapper can preserve them.
  const result = await query(
    `SELECT review_id, product_id, product_name, rating, review_text,
            to_json(created_at) AS created_at, to_json(updated_at) AS updated_at
     FROM public.get_reviews($1::integer)`,
    [memberId]
  );
  return result.rows;
};

const getComments = async (reviewId) => {
  const result = await query(commentThreadSql("$1::integer"), [reviewId]);
  return result.rows[0].comments;
};

const updateReview = async (memberId, reviewId, rating, reviewText) => {
  const result = await query(
    "SELECT public.update_review($1::integer, $2::integer, $3::integer, $4::text) AS review_id",
    [memberId, reviewId, rating, reviewText]
  );
  return result.rows[0].reviewId;
};

const deleteReview = async (memberId, reviewId) => {
  const result = await query(
    "SELECT public.delete_review($1::integer, $2::integer) AS review_id",
    [memberId, reviewId]
  );
  return result.rows[0].reviewId;
};

module.exports = { createReview, getReviews, getComments, updateReview, deleteReview };
