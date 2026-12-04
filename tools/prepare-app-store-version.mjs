import { sign } from "node:crypto";
import { appendFileSync } from "node:fs";

const appId = "6842915058";
const api = "https://api.appstoreconnect.apple.com";
const {
  PLATFORM, VERSION, OPERATION, GITHUB_STEP_SUMMARY,
  APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID, APP_STORE_CONNECT_PRIVATE_KEY,
} = process.env;

const platform = new Map([["iphone", "IOS"], ["macos", "MAC_OS"]]).get(PLATFORM);
if (!platform || !/^\d+\.\d+\.\d+$/.test(VERSION) || !["inspect", "prepare"].includes(OPERATION)) {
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

async function findVersion() {
  const query = new URLSearchParams({
    "filter[platform]": platform,
    "filter[versionString]": VERSION,
    "fields[appStoreVersions]": "platform,versionString,appVersionState,appStoreState,releaseType",
  });
  const versions = requireSuccess(await request("GET", `/v1/apps/${appId}/appStoreVersions?${query}`));
  return versions.find(version => version.attributes.platform === platform && version.attributes.versionString === VERSION);
}

let version = await findVersion();
if (!version && OPERATION === "prepare") {
  const created = await request("POST", "/v1/appStoreVersions", {
    data: {
      type: "appStoreVersions",
      attributes: { platform, versionString: VERSION, releaseType: "MANUAL" },
      relationships: { app: { data: { type: "apps", id: appId } } },
    },
  });
  if (created.response.status === 409) version = await findVersion();
  version ??= requireSuccess(created);
}

const state = version?.attributes.appVersionState ?? version?.attributes.appStoreState ?? "not found";
const releaseType = version?.attributes.releaseType;
const summary = `Cockpit Portfolio ${VERSION} · ${platform} · ${state}${releaseType ? ` · ${releaseType}` : ""}`;
console.log(summary);
if (GITHUB_STEP_SUMMARY) appendFileSync(GITHUB_STEP_SUMMARY, `\n### App Store version\n\n${summary}\n`);
