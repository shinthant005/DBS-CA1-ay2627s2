const express = require("express");
const { getSalesOrderSummary, getProductTypes } = require("../controllers/salesOrderSummaryController");
const { verifyToken, verifyAdmin } = require("../middleware/auth");

const router = express.Router();

router.use("/dashboard/salesOrderSummary", (req, res, next) => {
  res.set("Cache-Control", "no-store");
  next();
}, verifyToken, verifyAdmin);

router.get("/dashboard/salesOrderSummary", getSalesOrderSummary);
router.get("/dashboard/salesOrderSummary/productTypes", getProductTypes);

module.exports = router;
