const { test, eq, ok, Model, make, imageRow } = require("../harness.js")

// What a click acts on (#47). Each of these once acted on something else.

const ID_A = "aaaaaaaaaaaa"
const ID_B = "bbbbbbbbbbbb"
const project = (name, label, state) =>
  make(name, "", state || "running", { Labels: { "com.docker.compose.project": label } })

test("an image with a repository but no tag is removed by id, never as :latest", () => {
  for (const tag of ["<none>", ""]) {
    const [image] = Model.normalizeImages([imageRow({ ID: ID_A, Repository: "docker.io/x/app", Tag: tag })])
    eq(image.rowId, ID_A)
    ok(Model.removeCommand("images", image.rowId).indexOf("docker.io/x/app") === -1)
    ok(image.name.indexOf("docker.io/x/app") !== -1, "the row still says which image it was")
  }
})

test("two untagged images of one repository are two rows", () => {
  const images = Model.normalizeImages([
    imageRow({ ID: ID_A, Repository: "docker.io/x/app", Tag: "<none>" }),
    imageRow({ ID: ID_B, Repository: "docker.io/x/app", Tag: "<none>" })
  ])
  eq(images.map(i => i.rowId), [ID_A, ID_B])
})

test("an untagged id is one row, and none when a tag names the same image", () => {
  const twice = Model.normalizeImages([
    imageRow({ ID: ID_A, Repository: "docker.io/x/app", Tag: "<none>" }),
    imageRow({ ID: ID_A, Repository: "quay.io/y/app", Tag: "<none>" })
  ])
  eq(twice.map(i => i.rowId), [ID_A])
  // Removing by id here would take the tagged image with it.
  for (const flip of [false, true]) {
    const raw = [
      imageRow({ ID: ID_A, Repository: "docker.io/x/app", Tag: "<none>" }),
      imageRow({ ID: ID_A, Repository: "quay.io/y/app", Tag: "v1" })
    ]
    eq(Model.normalizeImages(flip ? raw.reverse() : raw).map(i => i.rowId), ["quay.io/y/app:v1"])
  }
})

test("projects that differ only past the title's width are stopped apart", () => {
  const long = "a-very-long-compose-project-name-"
  const sections = Model.sectionsFor([project("ab1", long + "one"), project("ab2", long + "two")])
  eq(sections.length, 2)
  eq(sections.map(s => Model.sectionAction(s).ids), [["ab1"], ["ab2"]])
  ok(sections[0].title.length <= 32, "only the title is shortened")
})

test("a project or volume named like an object member is just a name", () => {
  for (const name of ["constructor", "__proto__", "toString"]) {
    const [section] = Model.sectionsFor([project("ab1", name)])
    eq(section.title, name)
    eq(section.runningIds, ["ab1"])
    eq(Model.normalizeVolumes([{ Name: name === "__proto__" ? "x" : name }], [])[0].inUse, true)
  }
})

test("a paused container offers unpause, never start or remove", () => {
  const [row] = Model.rowsFor(Model.sectionsFor([make("held", "", "paused")]))
  eq(row.paused, true)
  eq(Model.actionsFor(Model.rowRecord(row)).map(a => a.verb), ["logs", "unpause"])
  ok(!Model.allowsVerb(row, "remove"))
  eq(Model.primaryVerb(make("held", "", "paused")), "unpause")
  eq(Model.primaryVerb(make("web", "", "running")), "stop")
  eq(Model.primaryVerb(make("db", "", "exited")), "start")
})

test("starting a group leaves its paused containers out", () => {
  const [mixed] = Model.sectionsFor([make("ab1", "shop", "paused"), make("ab2", "shop", "exited")])
  eq(Model.sectionAction(mixed), { verb: "start", ids: ["ab2"] })
  const [held] = Model.sectionsFor([make("ab1", "shop", "paused")])
  eq(Model.sectionAction(held), null)
  eq(held.toggle, "", "no button that does nothing")
})
