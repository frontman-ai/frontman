import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {appendFileSync, mkdtempSync, realpathSync, rmSync, writeFileSync} from "node:fs";
import {createRequire} from "node:module";
import {tmpdir} from "node:os";
import {dirname, join} from "node:path";
import {test, type TestContext} from "node:test";
import {setTimeout as delay} from "node:timers/promises";

const fromVite = createRequire(import.meta.resolve("vite"));
const fromFsevents = createRequire(fromVite.resolve("fsevents"));

function tempDirectory(t: TestContext) {
  const dir = realpathSync(mkdtempSync(join(tmpdir(), "frontman-native-")));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  return dir;
}

test("Vite's native fsevents watcher observes the file we write", async (t) => {
  const dir = tempDirectory(t);
  const target = join(dir, "watched-file");
  let observed = false;
  const stop = fromVite("fsevents").watch(dir, (path: string) => {
    if (path === target) observed = true;
  });
  try {
    for (let attempt = 0; attempt < 40 && !observed; attempt++) {
      appendFileSync(target, "x");
      await delay(250);
    }
    assert.ok(observed, `fsevents did not report ${target} within 10 seconds`);
  } finally {
    await stop();
  }
});

test("fsevents' injected node-gyp compiles a loadable Node-API addon", (t) => {
  const gyp = fromFsevents.resolve("node-gyp/bin/node-gyp.js");
  const version = execFileSync(process.execPath, [gyp, "--version"], {encoding: "utf8"}).trim();
  assert.ok(Number.parseInt(version.slice(1), 10) >= 13, `Unexpected node-gyp version: ${version}`);

  const dir = tempDirectory(t);
  writeFileSync(join(dir, "binding.gyp"), JSON.stringify({
    targets: [{target_name: "smoke", sources: ["smoke.c"]}],
  }));
  writeFileSync(join(dir, "smoke.c"), `#include <node_api.h>
NAPI_MODULE_INIT() {
  napi_value value;
  return napi_get_boolean(env, true, &value) == napi_ok ? value : NULL;
}
`);
  const nodePrefix = dirname(dirname(process.execPath));
  execFileSync(process.execPath, [gyp, "rebuild", `--nodedir=${nodePrefix}`], {
    cwd: dir, stdio: "inherit", timeout: 90_000,
  });
  assert.equal(fromFsevents(join(dir, "build/Release/smoke.node")), true);
});
