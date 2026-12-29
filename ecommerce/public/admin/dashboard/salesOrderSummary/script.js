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
const dashboardContent = document.getElementById("dashboardContent");
const adminNavigation = document.getElementById("adminNavigation");
const dashboardAccess = document.getElementById("dashboardAccess");
const accessStatus = document.getElementById("accessStatus");
const dashboardSignIn = document.getElementById("dashboardSignIn");

let displayedRows = [];
let loading = false;
let authorizedToken = null;

async function fetchDashboardData(url, token) {
  const response = await fetch(url, { headers: { Authorization: "Bearer " + token } });
  if (!response.ok) {
    const { message } = await response.json().catch(() => ({}));
    const error = new Error(message);
    error.status = response.status;
    throw error;
  }
  return response.json();
}

function showDashboardAccess(text, showSignIn = false) {
  dashboardContent.hidden = true;
  adminNavigation.hidden = true;
  authorizedToken = null;
  displayedRows = [];
  tableBody.replaceChildren();
  productType.options.length = 1;
  productType.disabled = true;
  exportButton.disabled = true;
  accessStatus.textContent = text;
  dashboardSignIn.hidden = !showSignIn;
  dashboardAccess.hidden = false;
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
    showDashboardAccess("Sign in with an administrator account to view sales.", true);
    return;
  }
  if (authorizedToken && authorizedToken !== token) {
    showDashboardAccess("Checking administrator access\u2026");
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
    if (localStorage.getItem("token") !== token) {
      showDashboardAccess("Your session has changed. Sign in again to view sales.", true);
      return;
    }
    if (catalog) {
      for (const type of catalog.productTypes) {
        productType.add(new Option(type, type));
      }
      productType.disabled = false;
    }
    displayedRows = summary.data;
    renderRows(displayedRows);
    exportButton.disabled = displayedRows.length === 0;
    authorizedToken = token;
    document.getElementById("navUsername").textContent = localStorage.getItem("username") || "Admin";
    dashboardAccess.hidden = true;
    adminNavigation.hidden = false;
    dashboardContent.hidden = false;
  } catch (err) {
    if (err.status === 401 || err.status === 403) {
      showDashboardAccess(err.message || "Sign in with an administrator account to view sales.", true);
      return;
    }
    const errorMessage = err.status === 400 && err.message
      ? err.message
      : "Could not load the sales dashboard. Please try again.";
    if (dashboardContent.hidden) {
      showDashboardAccess(errorMessage);
      return;
    }
    message.textContent = errorMessage;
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
  if (authorizedToken !== localStorage.getItem("token")) {
    showDashboardAccess("Your session has changed. Sign in again to view sales.", true);
    return;
  }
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
window.addEventListener("storage", (event) => {
  if (event.storageArea === localStorage && (event.key === "token" || event.key === null)) {
    showDashboardAccess("Your session has changed. Sign in again to view sales.", true);
  }
});
loadSummary();
