const reviewForm = document.getElementById("reviewForm");
const reviewStatus = document.getElementById("reviewStatus");
const reviewError = document.getElementById("reviewError");
const submitReview = document.getElementById("submitReview");
const token = localStorage.getItem("token");
const productId = Number(new URLSearchParams(window.location.search).get("productId"));

document.getElementById("logoutButton").addEventListener("click", () => {
  localStorage.clear();
  window.location.replace("/auth/login/");
});

if (!token) {
  window.location.replace("/auth/login/");
} else {
  document.getElementById("navUsername").textContent = localStorage.getItem("username") || "User";
  loadProduct();
}

async function loadProduct() {
  const chooseProduct = document.getElementById("chooseProductLink");
  if (!Number.isInteger(productId) || productId < 1 || productId > 2147483647) {
    reviewStatus.textContent = "Select a product before writing a review.";
    chooseProduct.hidden = false;
    return;
  }

  try {
    const response = await fetch(`/api/product/retrieve/${productId}`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (showSessionError(response)) return;

    if (!response.ok) {
      showError(response.status === 404 ? "Product not found." : "Could not load the product.");
      chooseProduct.hidden = false;
      return;
    }

    const { product } = await response.json();
    document.getElementById("reviewProductName").textContent = product.name;
    reviewForm.hidden = false;
  } catch {
    showError("Could not load the product. Please try again.");
    chooseProduct.hidden = false;
  } finally {
    reviewStatus.hidden = true;
  }
}

reviewForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  submitReview.disabled = true;
  reviewError.hidden = true;

  try {
    const response = await fetch("/api/review/create", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        productId,
        rating: reviewForm.elements.rating.valueAsNumber,
        reviewText: reviewForm.elements.reviewText.value,
      }),
    });
    if (showSessionError(response)) return;

    const data = await response.json();
    if (!response.ok) {
      showError(data.message || "Could not submit your review. Please try again.");
      return;
    }

    reviewForm.hidden = true;
    document.getElementById("reviewSuccess").hidden = false;
    document.getElementById("reviewSuccessText").textContent = "Review submitted successfully.";
    document.getElementById("viewMyReviewsLink").focus();
  } catch {
    showError("Could not submit your review. Please try again.");
  } finally {
    submitReview.disabled = false;
  }
});

function showSessionError(response) {
  if (response.status !== 401 && response.status !== 403) return false;

  showError("Your session is invalid or has expired. Please sign in again.");
  document.getElementById("signInLink").hidden = false;
  return true;
}

function showError(message) {
  reviewError.hidden = false;
  document.getElementById("reviewErrorText").textContent = message;
}
