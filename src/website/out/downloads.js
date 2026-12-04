const releaseRepository = "JohannesBauer98/Cockpit";
const releaseRoot = `https://github.com/${releaseRepository}/releases`;

function uploadedAsset(release, name) {
  const url = `${releaseRoot}/download/${release.tag_name}/${name}`;
  return release.assets?.find(asset =>
    asset.name === name && asset.browser_download_url === url && asset.state === "uploaded" &&
    Number.isFinite(asset.size) && asset.size > 0
  );
}

function releaseHighlights(lines) {
  const highlights = { de: [], en: [], generated: [] };
  let section;
  for (const line of lines) {
    if (/^#{1,6}\s/.test(line)) {
      const language = line.match(/^### Highlights \((DE|EN)\)\s*$/i)?.[1];
      section = language?.toLowerCase();
      if (/^## What's Changed\s*$/.test(line)) section = "generated";
      continue;
    }

    const bullet = line.match(/^[-*]\s+(.+)$/)?.[1].trim();
    if (!section || !bullet) continue;
    const note = section === "generated"
      ? bullet.replace(/ by @[\w-]+ in https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/pull\/\d+$/, "")
      : bullet;
    highlights[section].push(note);
  }
  return highlights;
}

function readReleases(feed) {
  const releases = [];
  for (const release of feed) {
    if (release.draft || release.prerelease || !/^v\d+\.\d+\.\d+$/.test(release.tag_name)) continue;
    const version = release.tag_name.slice(1);
    const published = new Date(release.published_at);
    const dmg = uploadedAsset(release, `Cockpit-${version}-macOS-arm64.dmg`);
    if (!release.published_at || !Number.isFinite(published.getTime()) || !dmg) continue;

    const body = (release.body ?? "").split(/\r?\n/);
    releases.push({
      version,
      published,
      dmg,
      source: uploadedAsset(release, "Cockpit-Quellcode.zip"),
      notes: `${releaseRoot}/tag/${release.tag_name}`,
      highlights: releaseHighlights(body),
      storesPublished: body.includes("<!-- cockpit-app-stores-published -->"),
    });
  }

  const versionOrder = new Intl.Collator("en", { numeric: true });
  return releases.sort((first, second) => versionOrder.compare(second.version, first.version));
}

function updateHighlights(list, release, language) {
  const localized = release.highlights[language];
  if (!localized.length && list.childElementCount) return;

  const english = release.highlights.en.length ? release.highlights.en : release.highlights.generated;
  const notes = localized.length ? localized : english;
  list.lang = localized.length ? language : "en";
  list.hidden = !notes.length;
  list.replaceChildren(...notes.slice(0, 3).map(note => {
    const item = document.createElement("li");
    item.textContent = note;
    return item;
  }));
}

function updateHistory(releases, locale) {
  const history = document.getElementById("release-history");
  const template = document.getElementById("release-entry-template");
  const existing = new Map(Array.from(history.children, item => [item.dataset.version, item]));
  const formatter = new Intl.DateTimeFormat(locale, {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  });
  const language = locale.startsWith("de") ? "de" : "en";
  const recent = releases.slice(0, 5).map((release, index) => {
    const fallback = existing.get(release.version);
    const item = fallback ?? template.content.firstElementChild.cloneNode(true);
    const current = index === 0;
    const tag = `v${release.version}`;
    if (!fallback || item.hasAttribute("data-current") !== current) {
      item.querySelector("details").open = current;
    }
    item.toggleAttribute("data-current", current);
    item.dataset.version = release.version;
    item.querySelector(".release-version").textContent = tag;

    const published = item.querySelector("time");
    published.dateTime = release.published.toISOString().slice(0, 10);
    published.textContent = formatter.format(release.published);

    const download = item.querySelector(".release-dmg");
    download.href = release.dmg.browser_download_url;
    download.hidden = current;
    item.querySelector(".release-dmg-version").textContent = ` (${tag})`;
    item.querySelector(".release-original").href = release.notes;

    const source = item.querySelector(".release-source");
    source.hidden = !release.source;
    if (release.source) {
      source.href = release.source.browser_download_url;
    } else {
      source.removeAttribute("href");
    }

    updateHighlights(item.querySelector(".release-highlights"), release, language);
    return item;
  });

  if (recent.length === existing.size && recent.every((item, index) => item === history.children[index])) return;

  const focused = document.activeElement;
  history.replaceChildren(...recent);
  if (history.contains(focused)) focused.focus({ preventScroll: true });
}

async function updateDownloads() {
  const response = await fetch(`https://api.github.com/repos/${releaseRepository}/releases?per_page=20`, {
    credentials: "omit",
    referrerPolicy: "no-referrer",
  });
  if (!response.ok) return;

  const releases = readReleases(await response.json());
  const [latest] = releases;
  if (!latest) return;

  const language = document.documentElement.lang;
  const locale = language === "en" ? "en-GB" : language;
  const size = new Intl.NumberFormat(locale, { maximumFractionDigits: 1 });
  document.getElementById("download-version").textContent = latest.version;
  document.getElementById("download-dmg").href = latest.dmg.browser_download_url;
  document.getElementById("download-size").textContent = `${size.format(latest.dmg.size / 1024 ** 2)} MiB`;

  const storeRelease = releases.find(release => release.storesPublished);
  if (storeRelease) {
    for (const card of document.querySelectorAll(".store-option")) {
      card.querySelector("[data-store-version]").textContent = storeRelease.version;
      card.querySelector("[data-store-pending]").hidden = true;
      card.querySelector("[data-store-available]").hidden = false;
    }
  }

  updateHistory(releases, locale);
}

updateDownloads().catch(() => {
  // The download pages include verified releases when GitHub is unavailable.
});
