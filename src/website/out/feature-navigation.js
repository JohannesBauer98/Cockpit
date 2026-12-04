const topicLinks = document.querySelectorAll(".topics a");
const chapters = Array.from(document.querySelectorAll(".chapter"));

function showTopic() {
  const selected = chapters.find(chapter => "#" + chapter.id === location.hash);
  if (!selected && location.hash && chapters.some(chapter => chapter.hidden)) return;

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
}

for (const link of topicLinks) {
  link.addEventListener("click", event => {
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    if (link.hash === location.hash) return;

    const oldURL = location.href;
    history.pushState(null, "", link.hash);
    // pushState preserves the viewport. Notify the topic and translation links.
    window.dispatchEvent(new HashChangeEvent("hashchange", { oldURL, newURL: location.href }));
  });
}

showTopic();
window.addEventListener("hashchange", showTopic);
