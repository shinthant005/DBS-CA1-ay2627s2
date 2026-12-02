const { query } = require("../config/database");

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

module.exports = { getReviews };
