let allProducts = [];
const detailDateFormat = new Intl.DateTimeFormat(undefined, {
  dateStyle: "medium",
  timeStyle: "short",
});

document.addEventListener("DOMContentLoaded", () => {
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const productId = new URLSearchParams(window.location.search).get("productId");
  if (productId === null) {
    loadProducts();
  } else {
    loadProductDetails(productId, token);
  }
});

// =============================================================
// TODO: Implement this function to create a comment
// This function should:
// 1. Read the review ID and comment text from the form
// 2. Send a POST request to /api/comment/create
// 3. Display a success or error message
// =============================================================
function createComment(reviewId) {
  // TODO: Students to implement this function
}

// =============================================================
// TODO: Implement this function to delete a comment
// This function should:
// 1. Read the comment ID from the form
// 2. Send a DELETE request to /api/comment/delete
// 3. Display a success or error message
// =============================================================
function deleteComment(commentId) {
  // TODO: Students to implement this function
}

async function loadProducts() {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (data.success) {
      allProducts = data.products;
      renderProducts(allProducts);
    } else {
      showError(data.message);
    }
  } catch (err) {
    showError("Failed to load products. Please try again.");
  }
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const countEl = document.getElementById("productCount");

  countEl.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;

  if (products.length === 0) {
    grid.innerHTML = `
      <div class="no-results">
        <div class="no-results-icon">🔍</div>
        <h3>No products found</h3>
        <p>Try adjusting your search or filter.</p>
      </div>`;
    return;
  }

  grid.innerHTML = products.map((p) => {
    const stockClass = p.stockQuantity === 0 ? "out" : p.stockQuantity < 20 ? "low" : "";
    const stockLabel = p.stockQuantity === 0 ? "Out of Stock" : `${p.stockQuantity} in stock`;
    return `
      <div class="product-card">
        <div class="product-image-wrapper">
          <div class="product-image-placeholder">🍶</div>
          <span class="product-type-badge">${p.productType || "Bottle"}</span>
        </div>
        <div class="product-body">
          <div class="product-name">${p.name}</div>
          <div class="product-description">${p.description || "No description available."}</div>
          <div class="product-country">🌏 Made in ${p.country || "N/A"}</div>
          <div class="product-meta">
            <span class="product-price">S$${parseFloat(p.unitPrice).toFixed(2)}</span>
            <span class="product-stock ${stockClass}">${stockLabel}</span>
          </div>
          <button type="button" class="btn-review" onclick="goToReview(${p.id})">
            ✍️ Write a Review
          </button>
          <a class="product-details-link" href="/product/retrieve/?productId=${encodeURIComponent(p.id)}">View Details</a>
        </div>
      </div>`;
  }).join("");
}

function filterProducts() {
  const search = document.getElementById("searchInput").value.toLowerCase();
  const category = document.getElementById("categoryFilter").value;
  const sort = document.getElementById("sortFilter").value;

  let filtered = allProducts.filter((p) => {
    const matchSearch =
      p.name.toLowerCase().includes(search) ||
      (p.description && p.description.toLowerCase().includes(search));
    const matchCategory = !category || p.productType === category;
    return matchSearch && matchCategory;
  });

  if (sort === "price-asc") filtered.sort((a, b) => a.unitPrice - b.unitPrice);
  else if (sort === "price-desc") filtered.sort((a, b) => b.unitPrice - a.unitPrice);
  else if (sort === "name-asc") filtered.sort((a, b) => a.name.localeCompare(b.name));

  renderProducts(filtered);
}

async function loadProductDetails(productId, token) {
  document.getElementById("catalogView").hidden = true;
  document.getElementById("catalogIntro").hidden = true;
  document.getElementById("pageTitle").textContent = "Product Details";
  document.getElementById("detailView").hidden = false;

  if (!/^[1-9]\d*$/.test(productId) || Number(productId) > 2147483647) {
    showError("Invalid product ID.");
    return;
  }

  const status = document.getElementById("detailStatus");
  status.hidden = false;
  try {
    const response = await fetch(`/api/product/retrieve/${productId}`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (response.status === 401 || response.status === 403) {
      showError("Your session is invalid or has expired. Please sign in again.");
      document.getElementById("signInLink").hidden = false;
      return;
    }

    const data = await response.json();
    if (!response.ok) {
      showError(data.message || "Could not load the product details.");
      return;
    }

    renderProductDetails(data.product);
    renderReviews(data.reviews);
  } catch {
    showError("Could not load the product details. Please try again.");
  } finally {
    status.hidden = true;
  }
}

function renderProductDetails(product) {
  const stock = Number(product.stockQuantity);
  document.getElementById("pageTitle").textContent = product.name;
  document.title = `${product.name} – HydroMax Shop`;
  document.getElementById("detailBadge").textContent = product.productType || "Bottle";
  document.getElementById("detailDescription").textContent = product.description || "No description available.";
  document.getElementById("detailCountry").textContent = `🌏 Made in ${product.country || "N/A"}`;
  document.getElementById("detailPrice").textContent = `S$${Number(product.unitPrice).toFixed(2)}`;

  const stockLabel = document.getElementById("detailStock");
  stockLabel.textContent = stock === 0 ? "Out of Stock" : `${stock} in stock`;
  stockLabel.classList.toggle("out", stock === 0);
  stockLabel.classList.toggle("low", stock > 0 && stock < 20);

  document.getElementById("detailWriteReview").href = `/review/create/?productId=${encodeURIComponent(product.id)}`;
  document.getElementById("productDetails").hidden = false;
}

function renderReviews(reviews) {
  const template = document.getElementById("productReviewTemplate");
  const cards = document.createDocumentFragment();

  for (const review of reviews) {
    const card = template.content.cloneNode(true);
    card.querySelector(".reviewer-name").textContent = review.memberUsername;
    card.querySelector(".review-rating").textContent = `Rating: ${review.rating}/5`;
    card.querySelector(".review-text").textContent = review.reviewText;
    setDetailTimestamp(card.querySelector(".review-created"), review.createdAt);

    if (review.updatedAt !== review.createdAt) {
      setDetailTimestamp(card.querySelector(".review-updated"), review.updatedAt);
      card.querySelector(".review-edited").hidden = false;
    }

    const comments = card.querySelector(".comment-list");
    card.querySelector(".comment-empty").hidden = review.comments.length > 0;
    comments.hidden = review.comments.length === 0;
    renderComments(comments, review.comments);
    cards.append(card);
  }

  document.getElementById("reviewList").replaceChildren(cards);
  document.getElementById("noReviews").hidden = reviews.length > 0;
  document.getElementById("productReviews").hidden = false;
}

function renderComments(thread, comments) {
  const rendered = new Map();

  // PostgreSQL returns each parent before its replies. Each review gets its own map.
  for (const comment of comments) {
    const item = document.createElement("li");
    const text = document.createElement("p");
    text.className = "comment-text";
    text.textContent = comment.isDeleted ? "[Deleted comment]" : comment.commentText;

    if (comment.isDeleted) {
      text.classList.add("comment-deleted");
    } else {
      const meta = document.createElement("div");
      meta.className = "comment-meta";
      const author = document.createElement("strong");
      author.textContent = comment.authorUsername;
      const timestamp = document.createElement("time");
      setDetailTimestamp(timestamp, comment.createdAt);
      meta.append(author, timestamp);
      item.append(meta);
    }
    item.append(text);

    const parent = rendered.get(comment.parentCommentId);
    if (parent) {
      if (!parent.replies) {
        parent.replies = document.createElement("ul");
        parent.replies.className = "comment-list comment-replies";
        parent.replies.classList.toggle("comment-replies-deep", comment.depth > 5);
        parent.item.append(parent.replies);
      }
      parent.replies.append(item);
    } else {
      thread.append(item);
    }
    rendered.set(comment.commentId, { item });
  }
}

function setDetailTimestamp(element, timestamp) {
  element.dateTime = timestamp;
  element.textContent = detailDateFormat.format(new Date(timestamp));
}

function goToReview(productId) {
  window.location.href = `/review/create/?productId=${productId}`;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

function showError(msg) {
  document.getElementById("messageText").textContent = msg;
  document.getElementById("message").hidden = false;
}
