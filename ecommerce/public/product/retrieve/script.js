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
    const memberId = Number(localStorage.getItem("memberId"));
    loadProductDetails(productId, { token, memberId });
  }
});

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

async function loadProductDetails(productId, session) {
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
      headers: { Authorization: `Bearer ${session.token}` },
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
    renderReviews(data.reviews, session);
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

function renderReviews(reviews, session) {
  const template = document.getElementById("productReviewTemplate");
  const cards = document.createDocumentFragment();

  for (const review of reviews) {
    const card = template.content.cloneNode(true);
    card.querySelector(".review-card").dataset.reviewId = review.id;
    card.querySelector(".reviewer-name").textContent = review.memberUsername;
    card.querySelector(".review-rating").textContent = `Rating: ${review.rating}/5`;
    card.querySelector(".review-text").textContent = review.reviewText;
    setDetailTimestamp(card.querySelector(".review-created"), review.createdAt);

    if (review.updatedAt !== review.createdAt) {
      setDetailTimestamp(card.querySelector(".review-updated"), review.updatedAt);
      card.querySelector(".review-edited").hidden = false;
    }

    const discussion = card.querySelector(".review-comments");
    if (session.memberId > 0 && session.memberId !== review.memberId) {
      discussion.querySelector(".comment-composer").append(
        makeCommentForm(discussion, review, session)
      );
    }
    renderDiscussion(discussion, review, review.comments, session);
    cards.append(card);
  }

  document.getElementById("reviewList").replaceChildren(cards);
  document.getElementById("noReviews").hidden = reviews.length > 0;
  document.getElementById("productReviews").hidden = false;
}

function renderDiscussion(discussion, review, comments, session) {
  const thread = discussion.querySelector(".comment-list");
  const items = document.createDocumentFragment();
  const rendered = new Map();

  // PostgreSQL returns each parent before its replies. Each review gets its own map.
  for (const comment of comments) {
    const item = document.createElement("li");
    item.dataset.commentId = comment.commentId;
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
    if (!comment.isDeleted && session.memberId > 0) {
      addCommentActions(item, discussion, review, comment, session);
    }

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
      items.append(item);
    }
    rendered.set(comment.commentId, { item });
  }

  thread.replaceChildren(items);
  thread.hidden = comments.length === 0;
  discussion.querySelector(".comment-empty").hidden = comments.length > 0;
}

function addCommentActions(item, discussion, review, comment, session) {
  const actions = document.createElement("div");
  actions.className = "comment-actions";
  const isCommentAuthor = session.memberId === comment.memberId;

  if (session.memberId !== review.memberId || !isCommentAuthor) {
    const reply = document.createElement("button");
    reply.type = "button";
    reply.textContent = "Reply";
    reply.setAttribute("aria-expanded", "false");
    reply.addEventListener("click", () => {
      const form = makeCommentForm(discussion, review, session, comment.commentId);
      const close = () => {
        form.remove();
        reply.hidden = false;
        reply.setAttribute("aria-expanded", "false");
        reply.focus();
      };
      const cancel = form.querySelector(".comment-cancel");
      cancel.hidden = false;
      cancel.addEventListener("click", close);
      reply.setAttribute("aria-expanded", "true");
      reply.hidden = true;
      actions.after(form);
      form.elements.commentText.focus();
    });
    actions.append(reply);
  }

  if (isCommentAuthor) {
    const remove = document.createElement("button");
    remove.type = "button";
    remove.className = "comment-delete";
    remove.textContent = "Delete";
    remove.addEventListener("click", () => {
      if (!window.confirm("Delete this comment? Existing replies will remain visible.")) return;
      saveCommentChange(discussion, review, session, {
        path: `/api/comment/delete/${comment.commentId}`,
        method: "DELETE",
        successMessage: "Comment deleted.",
      });
    });
    actions.append(remove);
  }

  if (actions.childElementCount) item.append(actions);
}

function makeCommentForm(discussion, review, session, parentCommentId = null) {
  const template = document.getElementById("commentFormTemplate");
  const form = template.content.querySelector("form").cloneNode(true);
  const isReply = parentCommentId !== null;
  form.querySelector(".comment-form-label").textContent = isReply ? "Write a reply" : "Add a comment";
  form.querySelector(".comment-submit").textContent = isReply ? "Post reply" : "Post comment";

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const saved = await saveCommentChange(discussion, review, session, {
      path: "/api/comment/create",
      method: "POST",
      body: { reviewId: review.id, parentCommentId, commentText: form.elements.commentText.value },
      successMessage: isReply ? "Reply posted." : "Comment posted.",
    });
    if (saved) form.reset();
  });
  return form;
}

async function saveCommentChange(discussion, review, session, change) {
  if (discussion.getAttribute("aria-busy") === "true") return false;
  discussion.setAttribute("aria-busy", "true");
  const status = discussion.querySelector(".comment-status");
  const controls = discussion.querySelectorAll("button, textarea");
  controls.forEach((control) => { control.disabled = true; });
  status.textContent = "";
  status.classList.remove("comment-status-error");

  const authHeaders = { Authorization: `Bearer ${session.token}` };
  let saved = false;
  try {
    const response = await fetch(change.path, {
      method: change.method,
      headers: change.body ? { ...authHeaders, "Content-Type": "application/json" } : authHeaders,
      body: change.body ? JSON.stringify(change.body) : undefined,
    });
    const data = await response.json();
    if (!response.ok) {
      status.classList.add("comment-status-error");
      status.textContent = data.message || "Could not save the comment change. Please try again.";
      return false;
    }
    saved = true;

    const refreshed = await fetch(`/api/review/retrieve/${review.id}/comments`, { headers: authHeaders });
    if (!refreshed.ok) throw new Error("Discussion refresh failed");
    const { comments } = await refreshed.json();
    renderDiscussion(discussion, review, comments, session);
    status.textContent = change.successMessage;
  } catch {
    status.classList.add("comment-status-error");
    status.textContent = saved
      ? `${change.successMessage} Reload the page to update the discussion.`
      : "Could not save the comment change. Please try again.";
  } finally {
    controls.forEach((control) => { control.disabled = false; });
    discussion.removeAttribute("aria-busy");
    status.focus({ preventScroll: true });
  }
  return saved;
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
