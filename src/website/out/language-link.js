const picker = document.querySelector(".language-picker");
const choices = picker.querySelectorAll("a");

function syncLanguageLinks() {
  for (const link of choices) {
    const page = new URL(link.href);
    page.hash = location.hash;
    link.href = page.href;
  }
}

syncLanguageLinks();
window.addEventListener("hashchange", syncLanguageLinks);

document.addEventListener("click", event => {
  if (!picker.contains(event.target) || event.target.closest("a")) {
    picker.open = false;
  }
});

picker.addEventListener("keydown", event => {
  if (event.key === "Escape" && picker.open) {
    picker.open = false;
    picker.querySelector("summary").focus();
  }
});

picker.addEventListener("focusout", event => {
  if (!picker.contains(event.relatedTarget)) picker.open = false;
});
