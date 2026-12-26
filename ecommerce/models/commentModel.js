const { query } = require("../config/database");

const createComment = async (memberId, reviewId, commentText, parentCommentId) => {
  const result = await query(
    "SELECT public.create_comment($1::integer, $2::integer, $3::text, $4::integer) AS comment_id",
    [memberId, reviewId, commentText, parentCommentId]
  );
  return result.rows[0].commentId;
};

const deleteComment = async (memberId, commentId) => {
  const result = await query(
    "SELECT public.delete_comment($1::integer, $2::integer) AS comment_id",
    [memberId, commentId]
  );
  return result.rows[0].commentId;
};

// The caller supplies a fixed SQL expression ($1::integer or an outer review column).
const commentThreadSql = (reviewIdExpression) => `
  SELECT COALESCE(json_agg(comment ORDER BY comment.comment_path), '[]'::json) AS comments
  FROM (
    SELECT thread.*, c.member_id
    FROM public.get_comments(${reviewIdExpression}) AS thread
    JOIN public.comment AS c ON c.id = thread.comment_id
  ) AS comment`;

module.exports = { createComment, deleteComment, commentThreadSql };
