// Accepts build requests from installed Zed builds and dispatches the `build`
// workflow. The GitHub token lives only here (as the GITHUB_TOKEN secret), so
// it is never shipped inside the binaries.
//
//   POST /request  {"os": "linux", "arch": "x86_64", "cpu": "znver4", "channel": "nightly"}
//
// `channel` is optional and defaults to "stable": builds from before nightly
// support don't send it.
//
// The workflow validates the inputs again (including the CPU name against
// rustc), this is only a first filter so junk never reaches GitHub.

const TARGETS = new Set([
  "windows-x86_64",
  "windows-aarch64",
  "linux-x86_64",
  "linux-aarch64",
  "macos-x86_64",
  "macos-aarch64",
]);
const CHANNELS = new Set(["stable", "nightly"]);
const CPU_PATTERN = /^[A-Za-z0-9._-]{1,64}$/;
const MAX_BODY_BYTES = 1024;

function reply(status, message) {
  return new Response(message + "\n", {
    status,
    headers: { "Content-Type": "text/plain; charset=utf-8" },
  });
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname !== "/request") {
      return reply(404, "Not found");
    }
    if (request.method !== "POST") {
      return reply(405, "Use POST");
    }

    const text = await request.text();
    if (text.length > MAX_BODY_BYTES) {
      return reply(413, "Request too large");
    }
    let body;
    try {
      body = JSON.parse(text);
    } catch {
      return reply(400, "Invalid JSON");
    }

    const { os, arch, cpu, channel = "stable" } = body ?? {};
    if (typeof os !== "string" || typeof arch !== "string" || !TARGETS.has(`${os}-${arch}`)) {
      return reply(400, "Unsupported os/arch");
    }
    // "native" would be the CPU of the GitHub runner, not the user's.
    if (typeof cpu !== "string" || !CPU_PATTERN.test(cpu) || cpu === "native") {
      return reply(400, "Invalid cpu");
    }
    if (typeof channel !== "string" || !CHANNELS.has(channel)) {
      return reply(400, "Unsupported channel");
    }

    // Optional Worker variables, only needed by forks.
    const repository = env.GITHUB_REPOSITORY || "rubcc95/zed-native-updater";
    const workflow = env.WORKFLOW_FILE || "build.yml";
    const ref = env.WORKFLOW_REF || "main";

    const response = await fetch(
      `https://api.github.com/repos/${repository}/actions/workflows/${workflow}/dispatches`,
      {
        method: "POST",
        headers: {
          Accept: "application/vnd.github+json",
          Authorization: `Bearer ${env.GITHUB_TOKEN}`,
          "Content-Type": "application/json",
          "User-Agent": "zed-native-updater-worker",
          "X-GitHub-Api-Version": "2022-11-28",
        },
        body: JSON.stringify({ ref, inputs: { os, arch, cpu, channel } }),
      },
    );

    if (!response.ok) {
      // GitHub's error body is logged but not returned: it may describe the
      // token or the repository settings.
      console.log("dispatch failed", response.status, await response.text());
      return reply(502, `GitHub rejected the request (${response.status})`);
    }
    console.log("dispatched", channel, os, arch, cpu);
    return reply(202, "Requested");
  },
};
