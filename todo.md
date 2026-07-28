"marker" is a simple markdown editor for macOS, designed to be lightweight and themable.

marker, by design, is not feature rich software. most of the features come from its upstream markdown processing and rendering features outlined in (<https://github.com/nodes-app/swift-markdown-engine>)

marker is opened in a directory containing markdown and txt files and can render them using swift markdown engine.

heavy inspiration from ghostty, zed (and their config files on this machine), and my other app, scrap, should be taken.

desired features:

- file explorer side panel (done, not perfect)
- Open with... option (done)
- tabs (done, not perfect)
- split view/multiple files open at once (done, not perfect)
- support for native macos transparency/blur/glass (done, not perfect)
- support for native macos materials (reacts to dark or light modes) (done, not perfect)
- rebind shortcuts in config file (to do)
- formatters/linters for english language (to do?)
- word tab autocomplete (inherited from SwiftMarkdownEngine)
- config file editable directly, optional settings gui that reflects current config file status (but doesn't have to expose everything like keybinds, etc). (to do)

current sprint — sidebar & editor fixes (post-first-live-test):

- folders open/close when clicking the row, not just the disclosure arrow. right now they open in the editor pane as if they were files, which is wrong
- right-click context menu on sidebar items. new file, open in finder, delete, rename
- .md extension should not be displayed on files. this is a markdown rendering app, we assume every file is markdown. only show an extension if it is NOT markdown (e.g. .txt)
- font family selector and font size setting. wired through to the editor
- no icon needed on file rows. this app only reads directories and markdown/text. anything not a folder is a document. folders keep their icon, files don't need one
- folders should have separate open and closed icons (folder / folder.open in SF Symbols)
- sort by options in the sidebar. name, date last modified, date created. not just alphabetical
- remove the root directory name from the top of the sidebar. instead, when scrolling through a large folder the parent folder entry should be sticky at the top. same for nested folders, so you can always see where a given file lives (like Finder)

implementation plan for current sprint:

these changes touch fileexplorerservice, fileexplorerview, settingsview, and editorpaneview.
the sticky headers are the only hard part — swiftui list doesn't support sticky section headers properly in sidebar style. the plan is to restructure the sidebar as a flat list with Section headers (one section per expanded directory). macos List section headers are naturally sticky. if that approach is too janky with dynamic sections appearing/disappearing, the fallback is an NSOutlineView wrapped in NSViewRepresentable with floatsGroupRows = true — that's how finder does it.

order of implementation:

  1. filenode model changes — add displayname (strips .md), modificationdate, creationdate
  2. sort options — new SortOption enum on fileexplorerservice, @Published, picker in sidebar
  3. hide .md extension — use displayname in filenoderow
  4. folder click fix — tapping a folder toggles expandedids instead of calling openfile
  5. open/closed folder icons — check expandedids state in filenoderow
  6. remove document icon — just delete the image from file rows
  7. context menu — .contextmenu on rows with new file / open in finder / delete / rename
  8. font settings — @appstorage for fontname + fontsize, pickers in settingsview, wired to native text view wrapper
  9. sticky headers + remove root header — Section-based list restructure (or nsoutlineview fallback)

longterm goals:

- theming support (ghostty/zed style, edited with a config file, no normal settings gui, integrates with macos system/window manager apis for native support)
- iOS port
