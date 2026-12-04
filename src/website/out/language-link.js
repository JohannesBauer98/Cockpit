const translation = document.querySelector(".language-picker a");
const translatedPage = new URL(translation.href);

function syncLanguageLink() {
  translatedPage.hash = location.hash;
  translation.href = translatedPage.href;
}

syncLanguageLink();
window.addEventListener("hashchange", syncLanguageLink);
