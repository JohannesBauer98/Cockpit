const languageLink = document.querySelector(".language-link");
const translatedPage = new URL(languageLink.href);

function updateLanguageLink() {
  translatedPage.hash = location.hash;
  languageLink.href = translatedPage.href;
}

updateLanguageLink();
window.addEventListener("hashchange", updateLanguageLink);
