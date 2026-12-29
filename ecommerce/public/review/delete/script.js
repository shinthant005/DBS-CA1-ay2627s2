const form = document.getElementById("deleteReviewForm");
const confirmDelete = document.getElementById("confirmDelete");
const reviewStatus = document.getElementById("reviewStatus");
const reviewError = document.getElementById("reviewError");
const signInLink = document.getElementById("signInLink");
const backToReviews = document.getElementById("backToReviews");
const token = localStorage.getItem("token");
const reviewIds = new URLSearchParams(window.location.search).getAll("reviewId");
const reviewId = Number(reviewIds[0]);
const dateFormat = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" });
const unavailableMessage = "Review not found or permission denied.";
const deleteErrorMessage = "Could not delete your review. Please try again.";

document.getElementById("logoutButton").addEventListener("click", () => {
  localStorage.clear();
  window.location.replace("/auth/login/");
});

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (form.hidden || confirmDelete.disabled) return;
  if (localStorage.getItem("token") !== token) {
    showSessionError();
    return;
  }

  confirmDelete.disabled = true;
  reviewError.hidden = true;
  try {
    const response = await fetch(`/api/review/delete/${reviewId}`, {
      method: "DELETE",
      headers: { Authorization: `Bearer ${token}` },
    });
    if (showAuthError(response)) return;
    if (response.status === 404) {
      showUnavailable(unavailableMessage);
      return;
    }
    if (!response.ok) {
      showError(deleteErrorMessage);
      return;
    }

    form.hidden = true;
    backToReviews.hidden = false;
    const success = document.getElementById("reviewSuccess");
    success.hidden = false;
    success.focus();
  } catch {
    showError(deleteErrorMessage);
  } finally {
    confirmDelete.disabled = false;
  }
});

loadReview();

async function loadReview() {
  try {
    if (!token) {
      showUnavailable("Sign in to manage your reviews.");
      signInLink.hidden = false;
      return;
    }
    document.getElementById("navUsername").textContent = localStorage.getItem("username") || "User";
    if (reviewIds.length !== 1 || !/^[1-9]\d*$/.test(reviewIds[0]) || reviewId > 2147483647) {
      showUnavailable("Select a review from My Reviews.");
      return;
    }

    const response = await fetch("/api/review/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (showAuthError(response)) return;
    if (!response.ok) throw new Error("Review request failed");
    const { reviews } = await response.json();
    const review = reviews.find((entry) => entry.reviewId === reviewId);
    if (!review) {
      showUnavailable(unavailableMessage);
      return;
    }
    if (localStorage.getItem("token") !== token) {
      showSessionError();
      return;
    }

    document.getElementById("reviewProductName").textContent = review.productName;
    document.getElementById("reviewRating").textContent = `Rating: ${review.rating}/5`;
    document.getElementById("reviewText").textContent = review.reviewText;
    setTimestamp("createdAt", review.createdAt);
    if (review.updatedAt !== review.createdAt) {
      setTimestamp("updatedAt", review.updatedAt);
      document.getElementById("updatedRow").hidden = false;
    }
    form.hidden = false;
  } catch {
    showUnavailable("Could not load your review. Please try again.");
  } finally {
    reviewStatus.hidden = true;
  }
}

function setTimestamp(id, timestamp) {
  const element = document.getElementById(id);
  element.dateTime = timestamp;
  element.textContent = dateFormat.format(new Date(timestamp));
}

function showAuthError(response) {
  if (response.status !== 401 && response.status !== 403) return false;
  showSessionError();
  return true;
}

function showSessionError() {
  showUnavailable("Your session is invalid or has expired. Please sign in again.");
  signInLink.hidden = false;
}

function showUnavailable(message) {
  form.hidden = true;
  backToReviews.hidden = false;
  showError(message);
}

function showError(message) {
  document.getElementById("reviewErrorText").textContent = message;
  reviewError.hidden = false;
}
