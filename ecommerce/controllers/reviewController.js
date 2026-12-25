const reviewModel = require("../models/reviewModel");
const reviewUnavailableMessage = "Review not found or permission denied.";

const creationValidationStatuses = new Map([
  ["Member does not exist.", 400],
  ["Product does not exist.", 404],
  ["Rating must be between 1 and 5.", 400],
  ["Review text cannot be empty.", 400],
  ["You can only review products from completed orders.", 400],
  ["You have already reviewed this product.", 409],
]);

const updateValidationStatuses = new Map([
  ["Rating must be between 1 and 5.", 400],
  ["Review text cannot be empty.", 400],
  [reviewUnavailableMessage, 404],
]);

// The review functions validate NULL as missing input.
const toPostgresInteger = (value) =>
  Number.isInteger(value) && value >= -2147483648 && value <= 2147483647 ? value : null;

const parseReviewId = (value) =>
  /^[1-9]\d*$/.test(value) ? toPostgresInteger(Number(value)) : null;

const createReview = async (req, res) => {
  const { productId, rating, reviewText } = req.body || {};

  try {
    const reviewId = await reviewModel.createReview(
      req.user.id,
      toPostgresInteger(productId),
      toPostgresInteger(rating),
      typeof reviewText === "string" ? reviewText.trim() : null
    );
    res.status(201).json({ success: true, reviewId });
  } catch (err) {
    const status = err.code === "P0001" && creationValidationStatuses.get(err.message);
    if (status) {
      return res.status(status).json({ success: false, message: err.message });
    }

    console.error("Failed to create member review:", err);
    res.status(500).json({ success: false, message: "Could not submit your review. Please try again." });
  }
};

const getMyReviews = async (req, res) => {
  res.set("Cache-Control", "no-store");

  try {
    const reviews = await reviewModel.getReviews(req.user.id);
    res.json({ success: true, reviews });
  } catch (err) {
    console.error("Failed to retrieve member reviews:", err);
    res.status(500).json({ success: false, message: "Could not load your reviews. Please try again." });
  }
};

const getReviewComments = async (req, res) => {
  res.set("Cache-Control", "no-store");
  const reviewId = parseReviewId(req.params.reviewId);
  if (reviewId === null) {
    return res.status(400).json({ success: false, message: "Invalid review ID." });
  }

  try {
    const comments = await reviewModel.getComments(reviewId);
    res.json({ success: true, comments });
  } catch (err) {
    if (err.code === "P0001" && err.message === "Review does not exist.") {
      return res.status(404).json({ success: false, message: "Review not found." });
    }

    console.error("Failed to retrieve review comments:", err.code || err.name);
    res.status(500).json({ success: false, message: "Could not load the comments. Please try again." });
  }
};

const updateReview = async (req, res) => {
  const reviewId = parseReviewId(req.params.reviewId);
  if (reviewId === null) {
    return res.status(400).json({ success: false, message: "Invalid review ID." });
  }

  const { rating, reviewText } = req.body || {};

  try {
    const updatedReviewId = await reviewModel.updateReview(
      req.user.id,
      reviewId,
      toPostgresInteger(rating),
      typeof reviewText === "string" ? reviewText.trim() : null
    );
    res.json({ success: true, reviewId: updatedReviewId });
  } catch (err) {
    const status = err.code === "P0001" && updateValidationStatuses.get(err.message);
    if (status) {
      return res.status(status).json({ success: false, message: err.message });
    }

    console.error("Failed to update member review:", err);
    res.status(500).json({ success: false, message: "Could not update your review. Please try again." });
  }
};

const deleteReview = async (req, res) => {
  const reviewId = parseReviewId(req.params.reviewId);
  if (reviewId === null) {
    return res.status(400).json({ success: false, message: "Invalid review ID." });
  }

  try {
    const deletedReviewId = await reviewModel.deleteReview(req.user.id, reviewId);
    res.json({ success: true, reviewId: deletedReviewId });
  } catch (err) {
    if (err.code === "P0001" && err.message === reviewUnavailableMessage) {
      return res.status(404).json({ success: false, message: reviewUnavailableMessage });
    }

    console.error("Failed to delete member review:", err);
    res.status(500).json({ success: false, message: "Could not delete your review. Please try again." });
  }
};

module.exports = { createReview, getMyReviews, getReviewComments, updateReview, deleteReview };
