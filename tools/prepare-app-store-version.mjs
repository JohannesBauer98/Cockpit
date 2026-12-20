import { sign } from "node:crypto";
import { appendFileSync } from "node:fs";

const bundleId = "dev.johannes-bauer.cockpit";
const api = "https://api.appstoreconnect.apple.com";
const {
  PLATFORM, VERSION, OPERATION, RELEASE_TAGS, GITHUB_OUTPUT, GITHUB_STEP_SUMMARY,
  APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID, APP_STORE_CONNECT_PRIVATE_KEY,
} = process.env;

const platforms = new Map([["iphone", ["IOS"]], ["macos", ["MAC_OS"]], ["both", ["IOS", "MAC_OS"]]]).get(PLATFORM);
const tags = RELEASE_TAGS ? JSON.parse(RELEASE_TAGS) : [`v${VERSION}`];
if (!platforms || !Array.isArray(tags) || tags.length === 0 ||
    !tags.every(tag => typeof tag === "string" && /^v\d+\.\d+\.\d+$/.test(tag)) ||
    !(OPERATION === "inspect" || (OPERATION === "prepare" && platforms.length === 1 && tags.length === 1))) {
  throw new Error("Provide an iPhone or macOS platform, a version, and an operation.");
}
if (!APP_STORE_CONNECT_KEY_ID || !APP_STORE_CONNECT_ISSUER_ID || !APP_STORE_CONNECT_PRIVATE_KEY) {
  throw new Error("Configure the App Store Connect key, issuer, and private key.");
}

function encode(value) {
  return Buffer.from(JSON.stringify(value)).toString("base64url");
}

const now = Math.floor(Date.now() / 1000);
const header = encode({ alg: "ES256", kid: APP_STORE_CONNECT_KEY_ID, typ: "JWT" });
const claims = encode({ iss: APP_STORE_CONNECT_ISSUER_ID, iat: now, exp: now + 300, aud: "appstoreconnect-v1" });
const unsigned = `${header}.${claims}`;
const signature = sign("sha256", Buffer.from(unsigned), {
  key: APP_STORE_CONNECT_PRIVATE_KEY,
  dsaEncoding: "ieee-p1363",
}).toString("base64url");

async function request(method, path, body) {
  const response = await fetch(api + path, {
    method,
    headers: {
      Authorization: `Bearer ${unsigned}.${signature}`,
      "Content-Type": "application/json",
    },
    body: body && JSON.stringify(body),
    redirect: "error",
    signal: AbortSignal.timeout(30_000),
  });
  const payload = await response.json().catch(() => ({}));
  return { response, payload };
}

function requireSuccess({ response, payload }) {
  if (response.ok) return payload.data;
  const details = payload.errors?.map(error => `${error.code}: ${error.detail || error.title}`).join("; ");
  throw new Error(`App Store Connect returned HTTP ${response.status}${details ? ` (${details})` : ""}`);
}

const appQuery = new URLSearchParams({
  "filter[bundleId]": bundleId,
  "fields[apps]": "bundleId",
});
const apps = requireSuccess(await request("GET", `/v1/apps?${appQuery}`));
if (apps.length !== 1 || apps[0].attributes?.bundleId !== bundleId || !apps[0].id) {
  throw new Error(`Expected one App Store Connect record for ${bundleId}.`);
}
const appId = apps[0].id;

async function findVersion(platform, versionString) {
  const query = new URLSearchParams({
    "filter[platform]": platform,
    "filter[versionString]": versionString,
    "fields[appStoreVersions]": "platform,versionString,appVersionState,appStoreState,releaseType",
  });
  const versions = requireSuccess(await request("GET", `/v1/apps/${appId}/appStoreVersions?${query}`));
  return versions.find(version => version.attributes.platform === platform && version.attributes.versionString === versionString);
}

async function resolveVersion(platform, versionString) {
  let version = await findVersion(platform, versionString);
  if (!version && OPERATION === "prepare") {
    const created = await request("POST", "/v1/appStoreVersions", {
      data: {
        type: "appStoreVersions",
        attributes: { platform, versionString, releaseType: "MANUAL" },
        relationships: { app: { data: { type: "apps", id: appId } } },
      },
    });
    if (created.response.status === 409) version = await findVersion(platform, versionString);
    version ??= requireSuccess(created);
  }
  const state = version?.attributes.appVersionState ?? version?.attributes.appStoreState ?? "not found";
  const releaseType = version?.attributes.releaseType;
  const summary = `Cockpit Portfolio ${versionString} · ${platform} · ${state}${releaseType ? ` · ${releaseType}` : ""}`;
  console.log(summary);
  if (GITHUB_STEP_SUMMARY) appendFileSync(GITHUB_STEP_SUMMARY, `\n- ${summary}\n`);
  return state === "READY_FOR_DISTRIBUTION" || state === "READY_FOR_SALE";
}

const publishedTags = [];
for (const tag of tags) {
  const available = await Promise.all(platforms.map(platform => resolveVersion(platform, tag.slice(1))));
  if (platforms.length === 2 && available.every(Boolean)) publishedTags.push(tag);
}
if (RELEASE_TAGS && GITHUB_OUTPUT) {
  appendFileSync(GITHUB_OUTPUT, `published-tags=${JSON.stringify(publishedTags)}\n`);
}
