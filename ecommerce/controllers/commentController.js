const commentModel = require("../models/commentModel");

const validationStatuses = new Map([
  ["Member does not exist.", 403],
  ["Review does not exist.", 404],
  ["Comment text cannot be empty.", 400],
  ["Review authors cannot post top-level comments on their own reviews.", 403],
  ["Parent comment does not exist.", 404],
  ["Parent comment belongs to a different review.", 400],
  ["Cannot reply directly to a deleted comment.", 409],
  ["Review authors can only reply to other members on their own reviews.", 403],
  ["Comment not found or permission denied.", 404],
]);

const isPostgresId = (value) => Number.isInteger(value) && value > 0 && value <= 2147483647;

function sendCommentError(res, err, fallback) {
  const status = err.code === "P0001" && validationStatuses.get(err.message);
  if (status) {
    return res.status(status).json({ success: false, message: err.message });
  }
  if (err.code === "22021") {
    return res.status(400).json({ success: false, message: "Comment text contains an invalid character." });
  }

  console.error(fallback, err.code || err.name);
  return res.status(500).json({ success: false, message: fallback });
}

const createComment = async (req, res) => {
  const { reviewId, parentCommentId = null, commentText } = req.body || {};
  if (!isPostgresId(reviewId)) {
    return res.status(400).json({ success: false, message: "Invalid review ID." });
  }
  if (parentCommentId !== null && !isPostgresId(parentCommentId)) {
    return res.status(400).json({ success: false, message: "Invalid parent comment ID." });
  }

  try {
    const commentId = await commentModel.createComment(
      req.user.id,
      reviewId,
      typeof commentText === "string" ? commentText : null,
      parentCommentId
    );
    res.status(201).json({ success: true, commentId });
  } catch (err) {
    sendCommentError(res, err, "Could not post your comment. Please try again.");
  }
};

const deleteComment = async (req, res) => {
  const value = req.params.commentId;
  const commentId = Number(value);
  if (!/^[1-9]\d*$/.test(value) || !isPostgresId(commentId)) {
    return res.status(400).json({ success: false, message: "Invalid comment ID." });
  }

  try {
    const deletedCommentId = await commentModel.deleteComment(req.user.id, commentId);
    res.json({ success: true, commentId: deletedCommentId });
  } catch (err) {
    sendCommentError(res, err, "Could not delete your comment. Please try again.");
  }
};

module.exports = { createComment, deleteComment };
