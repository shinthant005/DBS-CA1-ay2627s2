const productModel = require("../models/productModel");

const getAllProducts = async (req, res) => {
  try {
    const products = await productModel.getAllProducts();
    res.json({ success: true, products });
  } catch (err) {
    console.error(err);
    res.status(500).json({ success: false, message: "Server error." });
  }
};

const getProductById = async (req, res) => {
  res.set("Cache-Control", "no-store");
  const { id } = req.params;
  if (!/^[1-9]\d*$/.test(id) || Number(id) > 2147483647) {
    return res.status(400).json({ success: false, message: "Invalid product ID." });
  }

  try {
    const data = await productModel.getProductWithReviews(id);
    if (!data.product) {
      return res.status(404).json({ success: false, message: "Product not found." });
    }
    res.json({ success: true, ...data });
  } catch (err) {
    console.error("Failed to retrieve product details:", err.code || err.name);
    res.status(500).json({ success: false, message: "Could not load the product details. Please try again." });
  }
};

module.exports = { getAllProducts, getProductById };
