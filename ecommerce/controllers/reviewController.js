const reviewModel = require("../models/reviewModel");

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

module.exports = { getMyReviews };
