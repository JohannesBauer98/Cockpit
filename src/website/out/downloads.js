async function updateDownloads() {
  const repository = "JohannesBauer98/Cockpit";
  const releaseRoot = `https://github.com/${repository}/releases`;
  const response = await fetch(`https://api.github.com/repos/${repository}/releases?per_page=20`, {
    credentials: "omit",
    referrerPolicy: "no-referrer",
  });
  if (!response.ok) return;

  const releases = [];
  for (const release of await response.json()) {
    if (release.draft || release.prerelease || !/^v\d+\.\d+\.\d+$/.test(release.tag_name)) continue;
    const version = release.tag_name.slice(1);
    const assetName = `Cockpit-${version}-macOS-arm64.dmg`;
    const download = `${releaseRoot}/download/${release.tag_name}/${assetName}`;
    const published = new Date(release.published_at);
    const hasDownload = release.assets.some(asset =>
      asset.name === assetName && asset.browser_download_url === download && asset.state === "uploaded" && asset.size > 0
    );
    if (!release.published_at || !Number.isFinite(published.getTime()) || !hasDownload) continue;

    const storesPublished = release.body?.split(/\r?\n/).includes("<!-- cockpit-app-stores-published -->");
    releases.push({ version, download, published, storesPublished, notes: `${releaseRoot}/tag/${release.tag_name}` });
  }
  if (!releases.length) return;

  const versionOrder = new Intl.Collator("en", { numeric: true });
  releases.sort((first, second) => versionOrder.compare(second.version, first.version));
  const [latest] = releases;
  document.getElementById("download-version").textContent = `Cockpit ${latest.version}`;
  document.getElementById("download-dmg").href = latest.download;

  const storeRelease = releases.find(release => release.storesPublished);
  if (storeRelease) {
    for (const card of document.querySelectorAll(".store-option")) {
      card.querySelector("[data-store-version]").textContent = storeRelease.version;
      card.querySelector("[data-store-pending]").hidden = true;
      card.querySelector("[data-store-available]").hidden = false;
    }
  }

  const history = document.getElementById("release-history");
  const writtenNotes = new Map(Array.from(history.children, item => [item.dataset.version, item]));
  const dateFormat = new Intl.DateTimeFormat(document.documentElement.lang, { dateStyle: "long", timeZone: "UTC" });
  const recent = releases.slice(0, 5).map(release => {
    if (writtenNotes.has(release.version)) return writtenNotes.get(release.version);

    const item = document.createElement("li");
    const title = document.createElement("h3");
    title.textContent = release.version;
    const published = document.createElement("time");
    published.dateTime = release.published.toISOString().slice(0, 10);
    published.textContent = dateFormat.format(release.published);
    const notes = document.createElement("p");
    const link = document.createElement("a");
    link.href = release.notes;
    link.textContent = history.dataset.notesLabel;
    notes.append(link);
    item.append(title, published, notes);
    return item;
  });
  history.replaceChildren(...recent);
}

updateDownloads().catch(() => {
  // The download pages include a verified release when GitHub is unavailable.
});
