const topicLinks = document.querySelectorAll(".topics a");
const chapters = Array.from(document.querySelectorAll(".chapter"));

function showTopic(moveFocus) {
  const selected = chapters.find(chapter => "#" + chapter.id === location.hash);
  if (moveFocus && !selected && location.hash) return;

  const visible = selected || chapters[0];
  for (const chapter of chapters) {
    chapter.hidden = chapter !== visible;
  }
  for (const link of topicLinks) {
    if (link.hash === "#" + visible.id) {
      link.setAttribute("aria-current", "location");
    } else {
      link.removeAttribute("aria-current");
    }
  }
  if (moveFocus && selected) {
    selected.focus({ preventScroll: true });
    selected.scrollIntoView({ block: "start" });
  }
}

showTopic(false);
window.addEventListener("hashchange", () => showTopic(true));
