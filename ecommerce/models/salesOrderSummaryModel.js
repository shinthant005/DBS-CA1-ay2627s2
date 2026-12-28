const { query } = require("../config/database");

const getSalesOrderSummary = async ({ startDate, endDate, gender, productType, sortBy }) => {
  const result = await query(
    `SELECT product_id, product_name, product_type, completed_order_count,
            purchasing_member_count, total_quantity_sold, total_sales_value,
            to_json(latest_order_datetime) AS latest_order_datetime
     FROM public.get_sale_order_summary($1::date, $2::date, $3::text, $4::text, $5::text)
          WITH ORDINALITY AS summary
     ORDER BY summary.ordinality`,
    [startDate, endDate, gender, productType, sortBy]
  );
  return result.rows;
};

const getProductTypes = async () => {
  const result = await query(
    `SELECT DISTINCT product_type
     FROM public.product
     WHERE product_type IS NOT NULL AND btrim(product_type) <> ''
     ORDER BY product_type`
  );
  return result.rows.map(({ productType }) => productType);
};

module.exports = { getSalesOrderSummary, getProductTypes };
