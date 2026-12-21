const reviewForm = document.getElementById("reviewForm");
const reviewStatus = document.getElementById("reviewStatus");
const reviewError = document.getElementById("reviewError");
const saveReview = document.getElementById("saveReview");
const token = localStorage.getItem("token");
const reviewIdParam = new URLSearchParams(window.location.search).get("reviewId");
const reviewId = Number(reviewIdParam);

document.getElementById("logoutButton").addEventListener("click", () => {
  localStorage.clear();
  window.location.replace("/auth/login/");
});

if (!token) {
  window.location.replace("/auth/login/");
} else {
  document.getElementById("navUsername").textContent = localStorage.getItem("username") || "User";
  loadReview();
}

async function loadReview() {
  try {
    if (!reviewIdParam || !/^[1-9]\d*$/.test(reviewIdParam) || reviewId > 2147483647) {
      showError("Select a review from My Reviews.");
      return;
    }

    const response = await fetch("/api/review/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (showSessionError(response)) return;
    if (!response.ok) {
      showError("Could not load your review. Please try again.");
      return;
    }

    const { reviews } = await response.json();
    const review = reviews.find((entry) => entry.reviewId === reviewId);
    if (!review) {
      showError("Review not found or permission denied.");
      return;
    }

    document.getElementById("reviewProductName").textContent = review.productName;
    reviewForm.elements.rating.value = review.rating;
    reviewForm.elements.reviewText.value = review.reviewText;
    reviewForm.hidden = false;
  } catch {
    showError("Could not load your review. Please try again.");
  } finally {
    reviewStatus.hidden = true;
  }
}

reviewForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  saveReview.disabled = true;
  reviewError.hidden = true;

  try {
    const response = await fetch(`/api/review/update/${reviewId}`, {
      method: "PATCH",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        rating: reviewForm.elements.rating.valueAsNumber,
        reviewText: reviewForm.elements.reviewText.value,
      }),
    });
    if (showSessionError(response)) return;

    const data = await response.json();
    if (!response.ok) {
      showError(data.message || "Could not update your review. Please try again.");
      return;
    }

    reviewForm.hidden = true;
    document.getElementById("reviewSuccess").hidden = false;
    document.getElementById("backToReviews").focus();
  } catch {
    showError("Could not update your review. Please try again.");
  } finally {
    saveReview.disabled = false;
  }
});

function showSessionError(response) {
  if (response.status !== 401 && response.status !== 403) return false;

  showError("Your session is invalid or has expired. Please sign in again.");
  document.getElementById("signInLink").hidden = false;
  return true;
}

function showError(message) {
  document.getElementById("reviewErrorText").textContent = message;
  reviewError.hidden = false;
}
