const reviewStatus = document.getElementById("reviewStatus");
const reviewError = document.getElementById("reviewError");
const signInLink = document.getElementById("signInLink");
const reviewGrid = document.getElementById("reviewGrid");
const reviewCard = document.getElementById("reviewCard");
const dateFormat = new Intl.DateTimeFormat(undefined, {
  dateStyle: "medium",
  timeStyle: "short",
});

document.getElementById("logoutButton").addEventListener("click", () => {
  localStorage.clear();
  window.location.replace("/auth/login/");
});

loadReviews();

async function loadReviews() {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.replace("/auth/login/");
    return;
  }

  document.getElementById("navUsername").textContent = localStorage.getItem("username") || "User";

  try {
    const response = await fetch("/api/review/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });

    if (response.status === 401 || response.status === 403) {
      showSessionError();
      return;
    }
    if (!response.ok) {
      showError("Could not load your reviews. Please try again.");
      return;
    }

    const { reviews } = await response.json();
    renderReviews(reviews);
  } catch {
    showError("Could not load your reviews. Please try again.");
  }
}

function renderReviews(reviews) {
  const cards = document.createDocumentFragment();

  for (const review of reviews) {
    const card = reviewCard.content.firstElementChild.cloneNode(true);
    card.querySelector(".product-name").textContent = review.productName;
    card.querySelector(".product-price").textContent = `Rating: ${review.rating}/5`;
    card.querySelector(".review-text").textContent = review.reviewText;
    const editLink = card.querySelector(".review-edit");
    editLink.href = `/review/update/?reviewId=${encodeURIComponent(review.reviewId)}`;
    editLink.setAttribute("aria-label", `Edit review for ${review.productName}`);
    const deleteLink = card.querySelector(".review-delete");
    deleteLink.href = `/review/delete/?reviewId=${encodeURIComponent(review.reviewId)}`;
    deleteLink.setAttribute("aria-label", `Delete review for ${review.productName}`);
    setTimestamp(card.querySelector("[data-created-at]"), review.createdAt);

    if (review.updatedAt !== review.createdAt) {
      setTimestamp(card.querySelector("[data-updated-at]"), review.updatedAt);
      card.querySelector("[data-update-row]").hidden = false;
    }
    cards.append(card);
  }

  reviewGrid.replaceChildren(cards);
  reviewStatus.textContent = reviews.length
    ? `Showing ${reviews.length} review${reviews.length === 1 ? "" : "s"}`
    : "You haven't written any reviews yet.";
  reviewStatus.hidden = false;
}

function setTimestamp(element, timestamp) {
  element.dateTime = timestamp;
  element.textContent = dateFormat.format(new Date(timestamp));
}

function showError(message) {
  if (!reviewGrid.childElementCount) reviewStatus.hidden = true;
  document.getElementById("reviewErrorText").textContent = message;
  reviewError.hidden = false;
}

function showSessionError() {
  showError("Your session is invalid or has expired. Please sign in again.");
  signInLink.hidden = false;
}
