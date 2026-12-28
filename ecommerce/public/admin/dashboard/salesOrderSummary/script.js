const summaryUrl = "/api/admin/dashboard/salesOrderSummary";
const filterForm = document.getElementById("summaryFilters");
const productType = document.getElementById("productType");
const applyButton = document.getElementById("applyFilters");
const resetButton = document.getElementById("resetFilters");
const exportButton = document.getElementById("exportCsv");
const tableBody = document.getElementById("summaryTableBody");
const columns = [...document.querySelectorAll("#summaryTable th")];
const resultCount = document.getElementById("resultCount");
const message = document.getElementById("message");

let displayedRows = [];
let loading = false;

async function fetchDashboardData(url, token) {
  const response = await fetch(url, { headers: { Authorization: "Bearer " + token } });
  const result = await response.json();
  if (!response.ok) {
    throw new Error(result.message);
  }
  return result;
}

function showTableMessage(text) {
  const row = tableBody.insertRow();
  const cell = row.insertCell();
  cell.colSpan = columns.length;
  cell.className = "table-placeholder";
  cell.textContent = text;
}

function renderRows(rows) {
  tableBody.replaceChildren();
  resultCount.textContent = rows.length === 1 ? "1 product" : rows.length + " products";
  if (rows.length === 0) {
    showTableMessage("No completed sales match these filters.");
    return;
  }

  for (const row of rows) {
    const tableRow = tableBody.insertRow();
    for (const { dataset: { field } } of columns) {
      const value = row[field] ?? "";
      tableRow.insertCell().textContent = field === "latestOrderDatetime"
        ? value.replace("T", " ")
        : value;
    }
  }
}

async function loadSummary() {
  if (loading) return;
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.replace("/auth/login");
    return;
  }

  const params = new URLSearchParams();
  for (const [name, value] of new FormData(filterForm)) {
    if (value !== "") params.set(name, value);
  }

  loading = true;
  applyButton.disabled = true;
  resetButton.disabled = true;
  exportButton.disabled = true;
  displayedRows = [];
  message.hidden = true;
  resultCount.textContent = "Loading…";
  tableBody.replaceChildren();
  showTableMessage("Loading sales summary…");

  try {
    const [summary, catalog] = await Promise.all([
      fetchDashboardData(summaryUrl + "?" + params, token),
      productType.disabled ? fetchDashboardData(summaryUrl + "/productTypes", token) : null,
    ]);
    if (catalog) {
      for (const type of catalog.productTypes) {
        productType.add(new Option(type, type));
      }
      productType.disabled = false;
    }
    displayedRows = summary.data;
    renderRows(displayedRows);
    exportButton.disabled = displayedRows.length === 0;
  } catch (err) {
    message.textContent = err instanceof SyntaxError || err instanceof TypeError
      ? "Could not load the sales dashboard. Please try again."
      : err.message;
    message.hidden = false;
    resultCount.textContent = "Results unavailable";
    tableBody.replaceChildren();
    showTableMessage("Sales data could not be loaded.");
  } finally {
    loading = false;
    applyButton.disabled = false;
    resetButton.disabled = false;
  }
}

function csvCell(value, isText = false) {
  let text = String(value ?? "");
  // Defuse formula prefixes, including those preceded by whitespace or invisible characters.
  if (isText && /^[\s\p{Cf}\p{Cc}]*[=+\-@＝＋－＠\t\r\n]/u.test(text)) {
    text = "'" + text;
  }
  if (isText || /[",\r\n]/.test(text)) {
    return '"' + text.replaceAll('"', '""') + '"';
  }
  return text;
}

function exportCsv() {
  if (displayedRows.length === 0) return;

  const header = columns.map((column) => csvCell(column.textContent)).join(",");
  const records = displayedRows.map((row) => columns.map((column) =>
    csvCell(row[column.dataset.field], column.hasAttribute("data-csv-text"))
  ).join(","));
  const csv = "\uFEFF" + [header, ...records].join("\r\n") + "\r\n";
  const url = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = "hydromax-sales-order-summary-" + new Date().toISOString().slice(0, 10) + ".csv";
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

filterForm.addEventListener("submit", (event) => {
  event.preventDefault();
  loadSummary();
});

resetButton.addEventListener("click", () => {
  filterForm.reset();
  loadSummary();
});

exportButton.addEventListener("click", exportCsv);
document.getElementById("logout").addEventListener("click", () => {
  localStorage.clear();
  window.location.href = "/auth/login";
});
document.getElementById("navUsername").textContent = localStorage.getItem("username") || "Admin";
loadSummary();
