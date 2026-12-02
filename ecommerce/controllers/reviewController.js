const reviewModel = require("../models/reviewModel");

const creationValidationStatuses = new Map([
  ["Member does not exist.", 400],
  ["Product does not exist.", 404],
  ["Rating must be between 1 and 5.", 400],
  ["Review text cannot be empty.", 400],
  ["You can only review products from completed orders.", 400],
  ["You have already reviewed this product.", 409],
]);

// PostgreSQL treats NULL as missing input and validates it in create_review.
const toPostgresInteger = (value) =>
  Number.isInteger(value) && value >= -2147483648 && value <= 2147483647 ? value : null;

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

module.exports = { createReview, getMyReviews };
