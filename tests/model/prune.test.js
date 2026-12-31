const { test, eq, ok, Model, make, imageRow, volumeRow, networkRow } = require("../harness.js")

// A prune names what it takes (#14). In #10 one keypress and one confirm
// removed five real containers behind a question that named none of them.

const containers = () => [
  make("web", "shop", "running"),
  make("db", "shop", "exited"),
  make("migrate", "shop", "exited"),
  make("job", "", "created"),
  make("held", "", "paused"),
  make("old1", "", "exited"),
  make("old2", "", "exited")
]

test("a container prune takes the stopped ones, never a running or paused one", () => {
  eq(Model.pruneTargets("containers", containers()).map(c => c.name), ["db", "migrate", "job", "old1", "old2"])
})

test("images, volumes and networks take what Podman says is unused", () => {
  const images = Model.normalizeImages([
    imageRow({ ID: "aaaaaaaaaaaa", Repository: "localhost/demo/tools", Tag: "latest", Containers: "0" }),
    imageRow({ ID: "bbbbbbbbbbbb", Repository: "localhost/demo/shop", Tag: "latest", Containers: "3" })
  ])
  eq(Model.pruneTargets("images", images).map(i => i.name), ["localhost/demo/tools:latest"])

  const volumes = Model.normalizeVolumes([volumeRow({ Name: "demo-cache", Anonymous: true }), volumeRow({ Name: "demo-empty", Anonymous: true })], ["demo-empty"])
  eq(Model.pruneTargets("volumes", volumes).map(v => v.name), ["demo-empty"])

  const networks = Model.normalizeNetworks([
    networkRow({ ID: "aaa1", Name: "podman", Labels: "" }),
    networkRow({ ID: "aaa2", Name: "demo-net2", Labels: "" })
  ], ["podman", "demo-net2"])
  eq(Model.pruneTargets("networks", networks).map(n => n.name), ["demo-net2"])
})

test("the question counts and names what goes, three names then the rest", () => {
  eq(Model.pruneMessage("containers", containers(), {}),
    "Remove 5 stopped containers: db, migrate, job and 2 more?")
  const images = Model.normalizeImages([
    imageRow({ ID: "aaaaaaaaaaaa", Repository: "localhost/demo/tools", Tag: "latest", Containers: "0" })
  ])
  eq(Model.pruneMessage("images", images, {}), "Remove 1 unused image: localhost/demo/tools:latest?")
})

test("a volume prune still warns that the data goes with it", () => {
  const one = Model.normalizeVolumes([volumeRow({ Name: "demo-empty", Anonymous: true })], ["demo-empty"])
  eq(Model.pruneMessage("volumes", one, {}),
    "Remove 1 unused anonymous volume: demo-empty? Whatever is stored in it goes with it.")
  const two = Model.normalizeVolumes([volumeRow({ Name: "a", Anonymous: true }), volumeRow({ Name: "b", Anonymous: true })], ["a", "b"])
  ok(Model.pruneMessage("volumes", two, {}).endsWith("Whatever is stored in them goes with them."))
})

test("an active filter is called out, because a prune ignores it", () => {
  ok(Model.pruneMessage("containers", containers(), { filter: "web" })
    .endsWith(" The filter does not limit a prune."))
  ok(Model.pruneMessage("containers", containers(), { filter: "" }).indexOf("filter") === -1)
})

// The list always holds every container (#47), so hidden ones can be named.
test("hidden stopped containers are named, and said to be hidden", () => {
  const all = [make("web", "shop", "running"), make("db", "shop", "exited")]
  eq(Model.pruneMessage("containers", all, { showStopped: false }),
    "Remove 1 stopped container: db? They are hidden because Show stopped containers is off.")
  eq(Model.canPrune("containers", all), true)
  eq(Model.shownContainers(all, false).map(c => c.name), ["web"])
  eq(Model.shownContainers(all, true).length, 2)
  eq(Model.counts(Model.shownContainers([all[1]], false)).total, 0, "hideWhenEmpty still sees none")
})

test("nothing to take is no question at all", () => {
  eq(Model.pruneSpec("images", [], {}), null)
  eq(Model.pruneSpec("networks", null, {}), null)
})

// The question and the command are one list (#47): `podman ... prune` would take
// whatever is unused by the time you answer.
test("a prune removes exactly what it counted, on every tab", () => {
  eq(Model.pruneSpec("containers", containers(), {}).args,
    ["podman", "rm", "--ignore", "db", "migrate", "job", "old1", "old2"])
  const images = Model.normalizeImages([
    imageRow({ ID: "aaaaaaaaaaaa", Repository: "x/one", Tag: "1" }),
    imageRow({ ID: "aaaaaaaaaaaa", Repository: "x/two", Tag: "2" }),
    imageRow({ ID: "bbbbbbbbbbbb", Repository: "x/app", Tag: "<none>" }),
    imageRow({ ID: "cccccccccccc", Repository: "x/live", Tag: "1", Containers: "1" })
  ])
  eq(Model.pruneSpec("images", images, {}).args, ["podman", "rmi", "--no-prune", "x/one:1", "x/two:2", "bbbbbbbbbbbb"])
  const nets = Model.normalizeNetworks([networkRow({ ID: "aaa2", Name: "demo" })], ["demo"])
  eq(Model.pruneSpec("networks", nets, {}).args, ["podman", "network", "rm", "aaa2"])
})

test("a volume prune takes only what Podman itself calls anonymous", () => {
  const hex = "a".repeat(64), anon = "b".repeat(64)
  const names = [hex, anon, "labelled", "data"]
  const volumes = Model.normalizeVolumes([
    volumeRow({ Name: hex, Anonymous: false }),
    volumeRow({ Name: anon, Anonymous: true }),
    volumeRow({ Name: "labelled", Labels: "com.docker.volume.anonymous=", Anonymous: false }),
    volumeRow({ Name: "data" })
  ], names)
  eq(Model.pruneSpec("volumes", volumes, {}).args, ["podman", "volume", "rm", anon])
})

test("a stopped container in a pod is left to its pod", () => {
  const list = [make("ab1", "", "exited", { Pod: "b469ec08544c" }), make("ab2", "", "exited", { Pod: "" })]
  eq(Model.pruneSpec("containers", list, {}).args, ["podman", "rm", "--ignore", "ab2"])
})

// Stopping every running container at once asks the same kind of question a
// prune does (#19): one keystroke took them all down and named none of them.

test("stop-all is offered only while something is running", () => {
  eq(Model.stopAllSpec([]), null)
  eq(Model.stopAllSpec(null), null)
  eq(Model.stopAllSpec([make("db", "", "exited"), make("job", "", "created")]), null)
})

// A paused container is not up, so counts.running does not count it and the
// button is not offered for it either -- the same field governs both.
test("stop-all takes the running ones and leaves the rest alone", () => {
  const spec = Model.stopAllSpec(containers())
  eq(spec.args, ["podman", "stop", "web"])
  ok(spec.message.indexOf("db") === -1, "a stopped container is never named")
  ok(spec.message.indexOf("held") === -1, "nor a paused one")
})

test("stop-all and the button that offers it read the same field", () => {
  const paused = [make("held", "", "paused")]
  eq(Model.counts(paused).running, 0)
  eq(Model.stopAllSpec(paused), null)
})

test("one running container is named in the singular", () => {
  const spec = Model.stopAllSpec([make("web", "shop", "running")])
  eq(spec.args, ["podman", "stop", "web"])
  eq(spec.message, "Stop 1 running container: web?")
  eq(spec.label, "Stop all")
})

test("three are all named, with nothing left over", () => {
  const spec = Model.stopAllSpec([
    make("web", "", "running"), make("db", "", "running"), make("api", "", "running")
  ])
  eq(spec.message, "Stop 3 running containers: web, db, api?")
  ok(spec.message.indexOf("more") === -1)
})

test("past three, the rest are counted rather than listed", () => {
  const five = ["web", "db", "api", "cache", "queue"].map(n => make(n, "", "running"))
  const spec = Model.stopAllSpec(five)
  eq(spec.message, "Stop 5 running containers: web, db, api and 2 more?")
  eq(spec.args, ["podman", "stop", "web", "db", "api", "cache", "queue"])
})

test("a container with no name is named by its id", () => {
  const spec = Model.stopAllSpec([make("", "", "running", { ID: "7fd8eaad6bb6" })])
  ok(spec.message.indexOf("7fd8eaad6bb6") !== -1, spec.message)
})
