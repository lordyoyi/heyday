// The proposals folder: proposals are read or written only after every step of
// storageSteps() succeeded and storageProblem() finds nothing wrong.
// Run: TZ=America/Santiago node --test tests/*.test.js

const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { spawnSync } = require("node:child_process")
const M = require("../Model.js")

const DIR = "/home/me/.local/state/io.github.lordyoyi.heyday"

// Runs the steps the way Service.qml does: stop at the first failure.
function runSteps(dir) {
  const steps = M.storageSteps(dir)
  let uid = ""
  let out = ""
  for (let i = 0; i < steps.length; i++) {
    const r = spawnSync(steps[i][0], steps[i].slice(1), { encoding: "utf8" })
    if (r.status !== 0) return { failedAt: i }
    if (i === 2) uid = r.stdout.trim()
    out = r.stdout
  }
  return { problem: M.storageProblem(out, uid, dir) }
}

function tempHome() {
  return fs.mkdtempSync(path.join(os.tmpdir(), "heyday-storage-"))
}

test("storageSteps: make private, tighten files, who am I, then look", () => {
  const steps = M.storageSteps(DIR)
  assert.equal(steps.length, 4)
  assert.deepEqual(steps[0], ["install", "-d", "-m", "700", DIR])
  assert.equal(steps[1][0], "find")
  assert.deepEqual(steps[2], ["id", "-u"])
  assert.equal(steps[3][0], "find")
  assert.deepEqual(M.storageSteps(""), [])
  assert.deepEqual(M.storageSteps("relative/dir"), [])
})

test("storageProblem: a private folder and file of ours pass", () => {
  const ok = `1000 700 d ${DIR}\n1000 600 f ${DIR}/proposals.json\n`
  assert.equal(M.storageProblem(ok, "1000\n", DIR), "")
  assert.equal(M.storageProblem(`1000 700 d ${DIR}\n`, "1000", DIR), "", "no file yet is fine")
})

test("storageProblem: anything looser, foreign or odd is refused", () => {
  assert.equal(M.storageProblem(`1000 755 d ${DIR}\n`, "1000", DIR), "mode")
  assert.equal(M.storageProblem(`1000 700 d ${DIR}\n1000 644 f ${DIR}/proposals.json\n`, "1000", DIR), "mode")
  assert.equal(M.storageProblem(`1000 700 d ${DIR}\n1000 640 f ${DIR}/proposals.json.tmp\n`, "1000", DIR), "mode")
  assert.equal(M.storageProblem(`0 700 d ${DIR}\n`, "1000", DIR), "owner")
  assert.equal(M.storageProblem(`1000 700 d ${DIR}\n0 600 f ${DIR}/proposals.json\n`, "1000", DIR), "owner")
  assert.equal(M.storageProblem(`1000 777 l ${DIR}\n`, "1000", DIR), "type", "the folder is a symlink")
  assert.equal(M.storageProblem(`1000 700 d ${DIR}\n1000 777 l ${DIR}/proposals.json\n`, "1000", DIR), "type")
  assert.equal(M.storageProblem("", "1000", DIR), "missing")
  assert.equal(M.storageProblem(`1000 700 d ${DIR}\n`, "", DIR), "owner", "unknown uid")
  assert.equal(M.storageProblem("garbage\n", "1000", DIR), "type")
})

test("real folder: created private, a loose file is tightened, then it passes", () => {
  const home = tempHome()
  const dir = path.join(home, "state")
  assert.deepEqual(runSteps(dir), { problem: "" })
  assert.equal(fs.statSync(dir).mode & 0o777, 0o700)
  fs.chmodSync(dir, 0o755)
  fs.writeFileSync(path.join(dir, "proposals.json"), "{}", { mode: 0o644 })
  fs.chmodSync(path.join(dir, "proposals.json"), 0o644)
  assert.deepEqual(runSteps(dir), { problem: "" })
  assert.equal(fs.statSync(dir).mode & 0o777, 0o700)
  assert.equal(fs.statSync(path.join(dir, "proposals.json")).mode & 0o777, 0o600)
  fs.rmSync(home, { recursive: true, force: true })
})

test("real folder: a failed step stops everything", () => {
  const home = tempHome()
  const blocker = path.join(home, "state")
  fs.writeFileSync(blocker, "not a folder")
  assert.deepEqual(runSteps(path.join(blocker, "heyday")), { failedAt: 0 })
  fs.rmSync(home, { recursive: true, force: true })
})

test("real folder: a symlinked folder is refused", () => {
  const home = tempHome()
  const real = path.join(home, "real")
  fs.mkdirSync(real, { mode: 0o700 })
  const link = path.join(home, "state")
  fs.symlinkSync(real, link)
  const r = runSteps(link)
  assert.notEqual(r.problem, "", "never treated as fine")
  fs.rmSync(home, { recursive: true, force: true })
})
