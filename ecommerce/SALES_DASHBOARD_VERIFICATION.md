# HydroMax sales dashboard verification

The administrator dashboard is at `/admin/dashboard/salesOrderSummary/`. Run `npm start` from `ecommerce` and use the local URL printed by Express. The examples below use the project's default port, 3000.

## Verified results

The browser checks used headless Chrome 159 with the real local Express app and PostgreSQL database. The default dashboard showed 20 products. The combined example below returned four products in the same order in PostgreSQL, the API, the browser table, and the downloaded CSV.

| Database suite | Passed | Failed |
| --- | ---: | ---: |
| `03_review_tests.sql` | 17/17 | 0 |
| `05_comment_tests.sql` | 26/26 | 0 |
| `07_product_review_tests.sql` | 7/7 | 0 |
| `09_sale_order_summary_tests.sql` | 27/27 | 0 |
| **Total** | **77/77** | **0** |

- API results matched a direct call to the PostgreSQL function for the default view, start and end dates independently, a single inclusive date, both genders, product type, the combined filters, and all four sort keys. The catalog endpoint matched the distinct selectable types in PostgreSQL.
- Fourteen invalid API requests returned HTTP 400. They covered reversed dates, invalid date formats and calendar dates, invalid gender, product type or sort values, repeated and nested parameters, an unsupported filter, and a NUL character. Valid filters for January 1900 returned an empty array.
- Both endpoints accepted the administrator session, returned HTTP 401 for a missing token, and returned HTTP 403 for invalid, expired, or USER tokens. A USER request with an administrator role and member ID supplied by the browser still returned 403.
- Browser checks covered administrator sign-in, loading, all filters and sorts, reset, reversed dates, empty results, and direct navigation as a USER. The CSV downloaded in Chrome without a new request, including when the form had unapplied edits. Those edits left the applied results available for export.
- A browser-only test supplied product text containing commas, quotes, line breaks, Unicode, and formula prefixes. The downloaded CSV preserved the text or added a leading apostrophe where required. It also preserved a large signed decimal and a timestamp with microseconds. The synthetic response was used only for these CSV edge cases.
- An eligible existing USER created, retrieved, edited, and deleted a temporary review through Express. A temporary comment and nested reply were created and retrieved, the parent was soft-deleted, and the reply still appeared on the product page. Deleting the review cascaded to both comments. Row contents and counts matched before and after verification for the five original tables, reviews, and comments.

To rerun the four SQL suites in pgAdmin, open each file in a separate Query Tool tab connected to the app's database and execute the file from top to bottom, including its rollback. Capture the totals row in Data Output or Messages. With `psql`, run each file using `-v ON_ERROR_STOP=1 -f database/<file>` from `ecommerce` on your usual connection.

## Code flow

1. The login page stores the session's signed JWT. The dashboard sends it in the `Authorization` header on requests to `GET /api/admin/dashboard/salesOrderSummary` and `GET /api/admin/dashboard/salesOrderSummary/productTypes`.
2. The Express router runs `verifyToken` followed by `verifyAdmin`. The controller accepts the five named query parameters, checks their shape and date format, and returns safe messages for known PostgreSQL validation errors.
3. The model binds two `DATE` and three `TEXT` parameters to `public.get_sale_order_summary`. PostgreSQL validates the filters, selects completed orders, aggregates by product, and applies the chosen descending sort with product ID as the tie-breaker. The query preserves the function's output order and sends its timezone-free timestamps as text. PostgreSQL's big integer and decimal values are kept as strings through JSON and CSV.
4. The browser renders values as text and uses the returned rows in the same order for CSV. The product-type endpoint reads the actual catalog, so the dropdown also offers types that currently have zero matching sales.

## Manual screenshots

Maximize the browser, use desktop zoom at 100%, and keep the address bar visible. Capture the dashboard title, the note about completed orders and current prices, and the relevant filter and result states. Keep sign-in fields and authorization headers outside the frame.

1. **Default dashboard.** Sign in as an administrator, open `http://localhost:3000/admin/dashboard/salesOrderSummary/`, and click **Reset Filters** if needed. Capture the blank date fields, **All genders**, **All product types**, **Estimated sales value (highest first)**, and the **20 products** count from the verified local data.
2. **Combined filters.** Enter **1 February 2025** as Start Date and **30 April 2025** as End Date. Select **Female**, **Insulated Bottle**, and **Quantity sold (highest first)**. Click **Apply Filters**. Capture the filters, visible **Export CSV** button, and the rows for product IDs **2, 11, 3, 19** in that sequence.
3. **Invalid range.** Keep the combined settings and swap the dates. Click **Apply Filters** and capture the **Start date must be on or before end date.** message.
4. **Empty results.** Click **Reset Filters**, enter **1 January 1900** through **2 January 1900**, then click **Apply Filters**. Capture **0 products**, **No completed sales match these filters.**, and the disabled export button.
5. **USER access.** Open a private window and sign in with a normal USER account. Paste the dashboard URL into that window. Capture **Access denied. Admins only.** and the **Sign in** link. The dashboard, filters, results, and export control are hidden.

## Check the downloaded CSV

1. Apply the combined filters from screenshot 2. Click **Export CSV** and open `hydromax-sales-order-summary-YYYY-MM-DD.csv`, where the date is the export date.
2. Check for eight headers, four records, and product IDs **2, 11, 3, 19** in that sequence. The first record has quantity **2**, estimated value **69.80**, and latest timestamp **2025-03-05T13:00:00**. The table displays a space in place of the CSV timestamp's `T`.
3. Compare the records with this query in pgAdmin.

```sql
SELECT *
FROM public.get_sale_order_summary(
  DATE '2025-02-01', DATE '2025-04-30',
  'F', 'Insulated Bottle', 'total_quantity_sold'
);
```

4. To check export uses applied results, change **Gender** to **Male** without clicking **Apply Filters**, then export again. The rows should still match the four displayed results. Click **Apply Filters** to refresh them before the next export.
5. For exact decimals and timestamps, inspect the raw file in a text editor or import those columns as text in a spreadsheet. Spreadsheet programs can auto-format dates and round long numbers when opening a CSV directly.

## Check administrator and USER API access

Run this in the browser DevTools Console on the same local site. It prints the status only. Start in the administrator window, then repeat in the normal USER window.

```js
for (const suffix of ["", "/productTypes"]) {
  const response = await fetch("/api/admin/dashboard/salesOrderSummary" + suffix, {
    headers: { Authorization: "Bearer " + localStorage.getItem("token") },
  });
  console.log(suffix || "/summary", response.status);
}
```

The administrator gets **200** for both paths. The USER gets **403**. To check the missing-token case, omit the `headers` option and expect **401**. For the invalid-token case, replace the header value with `Bearer invalid-token` and expect **403**. Expiration was verified automatically using a locally signed, already-expired JWT, which also returned **403**.

## Interview preparation

| Question | Simple answer |
| --- | --- |
| Why is the dashboard administrator-only? | Express verifies the JWT signature and expiry, then checks the role claim issued by the server. |
| Why are the SQL parameters typed? | The casts match the function signature. The driver sends each filter as a value bound to a placeholder. |
| Why do the dates include both endpoints? | PostgreSQL compares the calendar date of the stored timestamp with inclusive lower and upper bounds. |
| Why does the default leave the dates blank? | It shows completed orders from the full available history, including the seeded data. |
| How does the query handle ties in the selected sort? | PostgreSQL orders the tied rows by ascending product ID. |
| Why is the sales value an estimate? | Order items do not store the price charged at checkout. The function multiplies sold quantity by the current unit price. |
| Why are the order and member counts per product? | An order or member can appear under multiple products. Adding the displayed distinct counts would double-count some orders or members. |
| How does the export match the page? | It serializes the same rows used to render the table, in the same order. It adds CSV quotes and protects formula-like text before downloading. |
| What happens when no products match? | The API returns an empty list, the page shows an empty result, and export is disabled. |

## Limits

- Sales figures use current prices. The latest order timestamp is the stored value without a time-zone conversion.
- Orders without a member contribute to all-gender sales and completed-order counts. The distinct member count excludes them.
- Existing test suites and API regression checks can advance PostgreSQL identity sequences. Temporary test rows were rolled back or deleted.
