const salesOrderSummaryModel = require("../models/salesOrderSummaryModel");

const filterNames = new Set(["startDate", "endDate", "gender", "productType", "sortBy"]);
const datePattern = /^\d{4}-\d{2}-\d{2}$/;
const validationMessages = new Map([
  ["Start and end dates must be finite.", "Enter valid start and end dates."],
  ["Start date must be on or before end date.", "Start date must be on or before end date."],
  ["Member gender must be F or M.", "Select Female, Male, or All genders."],
  ["Product type must match a type in the product catalog.", "Select a product type from the catalog."],
  ["Sort by must be total_sales_value, total_quantity_sold, completed_order_count, or latest_order_datetime.",
    "Select a supported sort option."],
]);

const getSalesOrderSummary = async (req, res) => {
  for (const [name, value] of Object.entries(req.query)) {
    if (!filterNames.has(name) || typeof value !== "string" || value.includes("\0")) {
      return res.status(400).json({ success: false, message: "Supply one value for each supported filter." });
    }
  }

  const { startDate, endDate, gender = null, productType = null, sortBy = "total_sales_value" } = req.query;
  if ([startDate, endDate].some((date) => date && !datePattern.test(date))) {
    return res.status(400).json({ success: false, message: "Enter dates in YYYY-MM-DD format." });
  }

  try {
    const rows = await salesOrderSummaryModel.getSalesOrderSummary({
      startDate: startDate || null, endDate: endDate || null, gender, productType, sortBy,
    });
    res.json({ success: true, data: rows });
  } catch (err) {
    if (err.code === "22007" || err.code === "22008") {
      return res.status(400).json({ success: false, message: "Enter valid start and end dates." });
    }
    if (err.code === "22023") {
      const message = validationMessages.get(err.message) || "Check the sales summary filters.";
      return res.status(400).json({ success: false, message });
    }
    console.error("Failed to load sales order summary:", err.code || err.name);
    res.status(500).json({ success: false, message: "Could not load the sales summary. Please try again." });
  }
};

const getProductTypes = async (req, res) => {
  try {
    const productTypes = await salesOrderSummaryModel.getProductTypes();
    res.json({ success: true, productTypes });
  } catch (err) {
    console.error("Failed to load dashboard product types:", err.code || err.name);
    res.status(500).json({ success: false, message: "Could not load product types. Please try again." });
  }
};

module.exports = { getSalesOrderSummary, getProductTypes };
