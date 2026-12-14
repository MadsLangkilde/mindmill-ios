import XCTest
@testable import MindWheelCore

final class ProjectsConfigTests: XCTestCase {
    let answer = parseJSONObject(#"""
    {"current": "android", "home": "/Users/me",
     "projects": [
       {"id": "acme", "title": "Acme Go",
        "locations": [
          {"name": "Android app", "path": "~/src/acme-android", "exists": true, "repository": true},
          {"name": "iOS app", "path": "~/src/acme-ios", "exists": false, "repository": true}
        ],
        "scopes": [
          {"id": "acme", "title": "Acme Go", "wide": true, "paths": ["~/src/acme-android", "~/src/acme-ios"], "remotes": [], "includes": [], "related": [], "entries": 40},
          {"id": "android", "title": "Android", "wide": false, "paths": ["~/src/acme-android"], "remotes": ["git@x:a.git"], "includes": ["ios"], "related": ["billing"], "entries": 12},
          {"id": "ios", "title": "iOS", "paths": ["~/src/acme-ios"], "entries": 3}
        ]},
       {"id": "billing", "title": "Billing",
        "locations": [{"name": "Service", "path": "~/src/billing"}],
        "scopes": [{"id": "billing", "title": "Billing", "wide": true, "paths": ["~/src/billing"]}]},
       {"title": "no id: skipped"}
     ]}
    """#)!

    var cfg: ProjectsConfig { ProjectsConfig.parse(answer) }
    var acme: ProjectInfo { cfg.project("acme")! }

    func testParsesProjectsLocationsAndScopes() {
        XCTAssertEqual(cfg.current, "android")
        XCTAssertEqual(cfg.home, "/Users/me")
        XCTAssertEqual(cfg.projects.map(\.id), ["acme", "billing"])
        XCTAssertEqual(acme.locations[1], ProjectLocation(name: "iOS app", path: "~/src/acme-ios", exists: false, repository: true))
        let android = acme.scopes[1]
        XCTAssertEqual(android.key, "id:android")
        XCTAssertEqual(android.includes, ["ios"])
        XCTAssertEqual(android.related, ["billing"])
        XCTAssertEqual(android.remotes, ["git@x:a.git"])
        XCTAssertEqual(android.entries, 12)
        XCTAssertEqual(acme.wideScope?.id, "acme")
        XCTAssertEqual(cfg.allScopes.map(\.id), ["acme", "android", "ios", "billing"])
        XCTAssertEqual(cfg.scopeTitle("android"), "Android")
    }

    func testParsesAFolderListing() {
        let l = FolderListing.parse(parseJSONObject(
            #"{"path": "~/src", "parent": "~", "folders": [{"name": "kb", "path": "~/src/kb", "repository": true}, {"path": "~/src/notes"}, {"name": "x"}]}"#)!)
        XCTAssertEqual(l.path, "~/src")
        XCTAssertEqual(l.parent, "~")
        XCTAssertEqual(l.name, "src")
        XCTAssertEqual(l.folders, [FolderListing.Folder(name: "kb", path: "~/src/kb", repository: true), FolderListing.Folder(name: "notes", path: "~/src/notes", repository: false)])
        XCTAssertNil(FolderListing.parse(parseJSONObject(#"{"path": "~", "parent": null, "folders": []}"#)!).parent)
    }

    func testAnUnchangedProjectSavesAsItCame() {
        let save = ProjectDraft.from(acme).forSave()
        XCTAssertEqual(save.text("id"), "acme")
        let project = save.obj("project")!
        XCTAssertEqual(project.string("title"), "Acme Go")
        XCTAssertNil(project["newId"])
        XCTAssertEqual(project.objects("locations").map { $0.string("name") }, ["Android app", "iOS app"])
        XCTAssertEqual(Set(project.objects("locations")[0].keys), ["name", "path"])
        let scopes = project.objects("scopes")
        XCTAssertEqual(scopes.map { $0.string("id") }, ["acme", "android", "ios"])
        XCTAssertEqual(scopes[0].bool("wide"), true)
        XCTAssertEqual(scopes[1].strings("includes"), ["ios"])
        XCTAssertEqual(scopes[1].strings("related"), ["billing"])
        XCTAssertEqual(scopes[1].strings("remotes"), ["git@x:a.git"])
        XCTAssertNil(scopes[1]["entries"])
    }

    func testANewProjectNeedsATitleAndALocation() {
        let d = ProjectDraft.new()
        XCTAssertTrue(d.isNew)
        XCTAssertEqual(d.problems(), ["Give the project a title.", "Add at least one location: a folder on the Mac the project's code is in."])
        let ready = d.withTitle("Garden").addLocation("~/src/garden", repository: true)
        XCTAssertEqual(ready.problems(), [])
        XCTAssertEqual(ready.locations, [ProjectLocation(name: "garden", path: "~/src/garden", repository: true)])

        let save = ready.withNewId(" garden-app ").forSave()
        XCTAssertEqual(save.text("id"), "")
        XCTAssertEqual(save.obj("project")?.string("newId"), "garden-app")
        XCTAssertEqual(save.obj("project")?.objects("scopes"), [])
        XCTAssertEqual(ready.withNewId("my garden").problems(), ["The id can't have spaces or slashes."])
    }

    func testTheFirstScopeIsProjectWideWithoutPathsOfItsOwn() {
        let d = ProjectDraft.new().withTitle("Garden").addLocation("~/a").addLocation("~/b").addScope("Garden").addScope("Web")
        let wide = d.scopes[0], web = d.scopes[1]
        XCTAssertTrue(wide.wide)
        XCTAssertEqual(wide.paths, [])
        XCTAssertFalse(web.wide)
        XCTAssertEqual(web.paths, [])
        XCTAssertNil(web.id)
        XCTAssertNotEqual(wide.key, web.key)
        let later = d.addLocation("~/c")
        XCTAssertEqual(later.wideScope?.paths, [])
        XCTAssertEqual(later.scope(web.key)?.paths, [])
        let saved = later.forSave().obj("project")!.objects("scopes")[1]
        XCTAssertNil(saved["id"])
        XCTAssertEqual(saved.string("title"), "Web")
    }

    func testAddingTheSameFolderTwiceAddsOneLocation() {
        let d = ProjectDraft.from(acme)
        XCTAssertEqual(d.addLocation("~/src/acme-android"), d)
    }

    func testRemovingALocationStopsScopesWorkingOnIt() {
        let d = ProjectDraft.from(acme).removeLocation("~/src/acme-ios")
        XCTAssertEqual(d.locations.map(\.path), ["~/src/acme-android"])
        XCTAssertEqual(d.scope("id:acme")?.paths, ["~/src/acme-android"])
        XCTAssertEqual(d.scope("id:ios")?.paths, [])
    }

    func testRenamingAndTogglingChangeOnlyThatScope() {
        let d = ProjectDraft.from(acme)
            .renameLocation("~/src/acme-ios", "iPhone app")
            .renameScope("id:ios", "iPhone")
            .togglePath("id:ios", "~/src/acme-android")
            .toggleInclude("id:ios", "android")
            .toggleRelated("id:ios", "billing")
            .toggleRelated("id:android", "billing")
        XCTAssertEqual(d.locations[1].name, "iPhone app")
        let ios = d.scope("id:ios")!
        XCTAssertEqual(ios.title, "iPhone")
        XCTAssertEqual(ios.id, "ios")
        XCTAssertEqual(ios.paths, ["~/src/acme-ios", "~/src/acme-android"])
        XCTAssertEqual(ios.includes, ["android"])
        XCTAssertEqual(ios.related, ["billing"])
        XCTAssertEqual(d.scope("id:android")?.related, [])
    }

    func testMakingAnotherScopeProjectWideLeavesExactlyOne() {
        let d = ProjectDraft.from(acme).setWide("id:android")
        XCTAssertEqual(d.scopes.filter(\.wide).map(\.id), ["android"])
        XCTAssertEqual(d.scope("id:android")?.includes, [])
    }

    func testRemovingAScopeIsDeletedOnSaveAndOthersStopUsingIt() {
        let d = ProjectDraft.from(acme).removeScope("id:ios")
        XCTAssertEqual(d.scopes.map(\.id), ["acme", "android"])
        XCTAssertEqual(d.scope("id:android")?.includes, [])
        XCTAssertEqual(d.removedScopes(acme).map(\.id), ["ios"])
        XCTAssertEqual(d.removedScopes(acme).first?.entries, 3)
        XCTAssertEqual(ProjectDraft.from(acme).removedScopes(acme), [])
        XCTAssertEqual(d.removedScopes(nil), [])
    }

    func testTheProjectWideScopeStaysWhileOthersNeedSomewhereToMoveTo() {
        let d = ProjectDraft.from(acme)
        XCTAssertFalse(d.canRemove("id:acme"))
        XCTAssertEqual(d.removeScope("id:acme"), d)
        XCTAssertTrue(d.canRemove("id:android"))
    }

    func testAScopeCanShowTheProjectsOtherSavedScopesAndReadAnyOther() {
        let d = ProjectDraft.from(acme).addScope("Web")
        XCTAssertEqual(d.includable("id:android").map(\.id), ["ios"])
        let newKey = d.scopes.last!.key
        XCTAssertEqual(d.includable(newKey).map(\.id), ["android", "ios"])
        XCTAssertEqual(d.readable("id:android", all: cfg.allScopes).map(\.id), ["acme", "ios", "billing"])
        XCTAssertEqual(d.readable("id:android", all: cfg.allScopes).last?.projectTitle, "Billing")
    }

    func testBlankAndRepeatedNamesAreProblems() {
        let d = ProjectDraft.from(acme)
            .renameLocation("~/src/acme-ios", "android APP")
            .renameLocation("~/src/acme-android", "Android app")
            .renameScope("id:ios", " ")
            .addScope("android")
        XCTAssertEqual(d.problems(), ["Two locations are called “Android app”.", "Every scope needs a title.", "Two scopes are called “Android”."])
        XCTAssertEqual(ProjectDraft.from(acme).renameLocation("~/src/acme-ios", "").problems(), ["Every location needs a name."])
    }

    func testScopesSaveOnlyPathsThatAreLocations() {
        let d = ProjectDraft.from(acme).togglePath("id:ios", "~/elsewhere")
        let ios = d.forSave().obj("project")!.objects("scopes")[2]
        XCTAssertEqual(ios.strings("paths"), ["~/src/acme-ios"])
    }
}
