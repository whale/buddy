// Talks to App Store Connect, for .github/workflows/testflight.yml. The same in every app.
//
//   node app-store-connect.mjs app <bundle ID>
//     prints Apple's number for the app
//   node app-store-connect.mjs send <app> <version> <build number> <.ipa>
//     sends the signed app, and waits until TestFlight has it
//
// Where there is a .github/testflight-setup.mjs, that uses ask() too.
import { sign } from "node:crypto";
import { appendFileSync, readFileSync } from "node:fs";
import { basename } from "node:path";

const { GITHUB_STEP_SUMMARY, BRANCH } = process.env;

function finish(sentence, kind) {
  console.error(kind ? `::${kind}::${sentence}` : sentence);
  appendFileSync(GITHUB_STEP_SUMMARY, `${sentence}\n`);
  process.exit(kind === "error" ? 1 : 0);
}

// With data it sends that, without it only reads. A new pass for every question, because Apple takes
// none that lasts over 20 minutes.
export async function ask(path, data, method = data ? "POST" : "GET") {
  const { APPLE_API_KEY, APPLE_API_ISSUER, APPLE_API_KEY_P8 } = process.env;
  const part = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const pass = `${part({ alg: "ES256", kid: APPLE_API_KEY, typ: "JWT" })}.${part({ iss: APPLE_API_ISSUER, iat: now, exp: now + 300, aud: "appstoreconnect-v1" })}`;
  const signature = sign("sha256", Buffer.from(pass), { key: APPLE_API_KEY_P8, dsaEncoding: "ieee-p1363" });
  const answer = await fetch(`https://api.appstoreconnect.apple.com${path}`, {
    method,
    headers: { Authorization: `Bearer ${pass}.${signature.toString("base64url")}`, "Content-Type": "application/json" },
    body: data && JSON.stringify({ data }),
    signal: AbortSignal.timeout(30_000),
  });
  if (answer.status === 401) throw new Error("Apple doesn't know this key.");
  if (answer.status === 204) return {};
  const body = await answer.json();
  if (!answer.ok) {
    const why = body.errors?.map((e) => e.detail ?? e.title).join(" ") || `error ${answer.status}`;
    throw Object.assign(new Error(why), { status: answer.status });
  }
  return body;
}

async function app(bundleId) {
  let apps;
  try {
    apps = (await ask(`/v1/apps?filter[bundleId]=${bundleId}`)).data;
  } catch (error) {
    finish(`Nothing was built or sent, because App Store Connect couldn't be asked about the app: ${error.message}`, "error");
  }
  const found = apps.find((one) => one.attributes.bundleId === bundleId);
  if (!found) finish(`Nothing was built or sent, because App Store Connect has no app with the bundle ID ${bundleId} yet (docs/TESTFLIGHT.md, Setup).`, "error");
  console.log(found.id);
}

// Through Apple's own way for programs: https://developer.apple.com/videos/play/wwdc2025/324/
async function send(appId, version, number, file) {
  try {
    // On a second try of the same run, Apple can have it already.
    const { data: [earlier] } = await ask(`/v1/apps/${appId}/buildUploads?filter[cfBundleVersion]=${number}`);
    if (["PROCESSING", "COMPLETE"].includes(earlier?.attributes.state?.state)) return await confirm(appId, number);
    const ipa = readFileSync(file);
    const { data: upload } = await ask("/v1/buildUploads", {
      type: "buildUploads",
      attributes: { platform: "IOS", cfBundleShortVersionString: version, cfBundleVersion: number },
      relationships: { app: { data: { type: "apps", id: appId } } },
    });
    const { data: { id, attributes } } = await ask("/v1/buildUploadFiles", {
      type: "buildUploadFiles",
      attributes: { assetType: "ASSET", uti: "com.apple.ipa", fileName: basename(file), fileSize: ipa.length },
      relationships: { buildUpload: { data: { type: "buildUploads", id: upload.id } } },
    });
    // Apple says where each piece of the file goes.
    for (const piece of attributes.uploadOperations) await put(piece, ipa.subarray(piece.offset, piece.offset + piece.length));
    await ask(`/v1/buildUploadFiles/${id}`, { type: "buildUploadFiles", id, attributes: { uploaded: true } }, "PATCH").catch((error) => {
      // Without a clear no from Apple, the app can still be there. Then the question below decides.
      if (error.status < 500) throw error;
      console.error(`Apple's answer didn't arrive: ${error.message}`);
    });
  } catch (error) {
    finish(`Apple didn't take the app, so there is no new version on TestFlight. The reason: ${error.message}`, "error");
  }
  // Taken isn't the same as there: Apple can still drop it while it processes.
  await confirm(appId, number);
}

async function put({ url, method, requestHeaders }, body, tries = 3) {
  try {
    const headers = Object.fromEntries(requestHeaders.map(({ name, value }) => [name, value]));
    const answer = await fetch(url, { method, headers, body, signal: AbortSignal.timeout(300_000) });
    if (!answer.ok) throw new Error(`a piece of the app didn't arrive (error ${answer.status}).`);
  } catch (error) {
    if (tries === 1) throw error;
    await put({ url, method, requestHeaders }, body, tries - 1);
  }
}

async function confirm(appId, number) {
  const what = `Build ${number}, from the branch ${BRANCH},`;
  let last = "it doesn't show the build yet";
  let ready = 0;
  for (const end = Date.now() + 20 * 60_000; Date.now() < end; await new Promise((next) => setTimeout(next, 30_000))) {
    let build, beta, upload;
    try {
      const builds = await ask(`/v1/builds?filter[app]=${appId}&filter[version]=${number}&include=buildBetaDetail`);
      build = builds.data[0]?.attributes.processingState;
      beta = builds.included?.[0]?.attributes;
      upload = (await ask(`/v1/apps/${appId}/buildUploads?filter[cfBundleVersion]=${number}`)).data[0]?.attributes.state;
    } catch (error) {
      console.error(`Apple didn't answer, trying again: ${error.message}`);
    }
    if (build || upload) last = `the upload is ${upload?.state ?? "unknown"}, the build is ${build ?? "not there"} and testing is ${beta?.internalBuildState ?? "not open"}`;
    console.error(`Apple says: ${last}.`);

    if (["FAILED", "INVALID"].includes(build) || upload?.state === "FAILED") {
      const why = upload?.errors?.map((e) => e.description).join(" ") || "The reason is in Apple's email to the account.";
      finish(`${what} is not on TestFlight: Apple refused it. ${why}`, "error");
    }
    if (build !== "VALID") continue;
    if (beta?.internalBuildState === "IN_BETA_TESTING") {
      // This job gives it to no external group. Only this one state is Apple's word that none has it.
      const outside = beta.externalBuildState;
      if (outside === "READY_FOR_BETA_SUBMISSION") finish(`${what} is on TestFlight, ready to install. Friends in an external group don't get it.`);
      finish(`${what} is on TestFlight, ready to install. Friends in an external group may get it too: Apple's state for them is ${outside ?? "missing"}, not READY_FOR_BETA_SUBMISSION. App Store Connect shows which groups have it.`, "warning");
    }
    // Handing it to the testers can take a moment longer.
    if (beta?.internalBuildState === "READY_FOR_BETA_TESTING" && ++ready > 4) finish(`${what} is on TestFlight, but nobody can install it yet: no testing group has it. A chat on Whale's Mac runs the setup again (docs/TESTFLIGHT.md, Setup).`, "warning");
  }
  finish(`${what} was sent, but Apple didn't confirm it within 20 minutes: ${last}. Don't count on it until App Store Connect shows it.`, "error");
}

if (basename(process.argv[1]) === "app-store-connect.mjs") {
  const [command, ...args] = process.argv.slice(2);
  await { app, send }[command](...args);
}
