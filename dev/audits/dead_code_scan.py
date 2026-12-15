#!/usr/bin/env python3
"""The dead-code audit's scanner (#2946): reproducible, from `git ls-files`.

Run from the repository root, on a clean checkout:

    python3 dev/audits/dead_code_scan.py launch-args > /tmp/launch-args.json
    python3 dev/audits/dead_code_scan.py decls       > /tmp/decls.json
    python3 dev/audits/dead_code_scan.py assets      > /tmp/assets.json
    python3 dev/audits/dead_code_scan.py strings     > /tmp/strings.json
    python3 dev/audits/dead_code_scan.py fixtures    > /tmp/fixtures.json

It reads the tracked files only, never builds, and needs nothing but Python 3
and git. It is a text scan, not a compiler: every list it prints is a list of
CANDIDATES, to be checked by hand (see dev/audits/dead-code-2026-12.md,
"Method and limits").
"""
import collections
import json
import os
import re
import subprocess
import sys


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


FILES = git("ls-files").splitlines()
SWIFT = [f for f in FILES if f.endswith(".swift")]
TEXT_EXT = (".swift", ".md", ".sh", ".py", ".yml", ".yaml", ".json", ".xcscheme", ".plist", ".txt", ".strings",
            ".xcconfig", ".rb", ".js", ".html")
TEXT = [f for f in FILES if f.endswith(TEXT_EXT) and "/Flags.xcassets/" not in f]
# Generated code is never hand-written dead code: the protobuf/Connect stubs.
GENERATED = re.compile(r"(\.pb\.swift|\.connect\.swift|/Generated/)")

_cache = {}


def read(path):
    if path not in _cache:
        try:
            with open(path, encoding="utf-8", errors="replace") as handle:
                _cache[path] = handle.read()
        except OSError:
            _cache[path] = ""
    return _cache[path]


def target_of(path):
    """The module a Swift file compiles into: (package, target), App, or UITests."""
    m = re.match(r"Packages/[^/]+/([^/]+)/(Sources|Tests)/([^/]+)/", path)
    if m:
        return m.group(1), m.group(3), m.group(2) == "Tests"
    if path.startswith("App/"):
        return "App", "App", False
    if path.startswith("UITests/"):
        return "UITests", "UITests", True
    return None, None, False


def is_test(path):
    """A test file. Mock and fixture targets are NOT tests: the mock app runs on them."""
    return "/Tests/" in path or path.startswith("UITests/")


def strip_comments(source):
    """Swift source with // and /* */ comments blanked (string literals kept)."""
    out, i, n = [], 0, len(source)
    in_str = False
    while i < n:
        c = source[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(source[i + 1])
                i += 2
                continue
            if c == '"':
                in_str = False
            i += 1
            continue
        if c == '"':
            in_str = True
            out.append(c)
            i += 1
            continue
        if source.startswith("//", i):
            j = source.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
            continue
        if source.startswith("/*", i):
            j = source.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", source[i:j]))
            i = j
            continue
        out.append(c)
        i += 1
    return "".join(out)


_code_cache = {}


def code(path):
    if path not in _code_cache:
        _code_cache[path] = strip_comments(read(path))
    return _code_cache[path]


def doc_above(lines, index):
    """The /// or // comment block right above line `index`."""
    block = []
    j = index - 1
    while j >= 0 and lines[j].strip().startswith("//"):
        block.insert(0, re.sub(r"^\s*///?\s?", "", lines[j]))
        j -= 1
    return " ".join(block).strip()


ISSUE = re.compile(r"#(\d{3,4})\b")


def first_commits(tokens):
    """The commit whose diff first added each token, oldest first (one history pass)."""
    found = {}
    proc = subprocess.Popen(
        ["git", "log", "--reverse", "--no-merges", "-p", "--unified=0", "--format=\x01%h %s", "--",
         "*.swift", "*.sh", "*.py", "*.md"],
        stdout=subprocess.PIPE, text=True, errors="replace")
    commit = None
    pattern = re.compile(r'"(-[a-z0-9][a-z0-9-]*)"')
    for line in proc.stdout:
        if line.startswith("\x01"):
            commit = line[1:].strip()
            continue
        if line.startswith("+") and not line.startswith("+++"):
            for token in pattern.findall(line):
                if token in tokens and token not in found:
                    found[token] = commit
    proc.wait()
    return found


# --------------------------------------------------------------- launch args

DEV_TOOL = re.compile(
    r"(log|trace|probe|audit|dump|catalog|gallery|playground|demo|lab|capture|tree|measure|bench|stress|"
    r"record|shot|frame|fps|hitch|seed|open|start|auto|hold|delay|page-size|mock|fixture|cache|fleet|reset|"
    r"jump|goto|go-to|show|force|fake|slow|fail|error|offline|stall|reveal-at|at-|-index|-id|user|post-id|"
    r"select|tab-|route|deeplink|deep-link|scenario|state|empty|loading|unavailable|no-|skip|instant|"
    r"time|clock|speed|scale|count|limit|size|grace|seconds|pause|paused|step|drive|fling|scroll|swipe-|"
    r"drag|tap|press|repeat|loop|cycle|sample|harness|screenshot|snapshot|overlay|grid|guides|debug|"
    r"inspect|print|verbose|signpost|perf|budget|cold|warm|relaunch|launch|login|logout|guest|sign|"
    r"account|token|locale|lang|region|dark|light|appearance|contrast|dynamic-type|content-size)")


def launch_args():
    decl = re.compile(
        r'^\s*(?:(?:public|internal|private|fileprivate|nonisolated)\s+)*static\s+(?:let|var)\s+(\w+)'
        r'(?:\s*:\s*LaunchArgument)?\s*=\s*LaunchArgument\("(-[^"]+)"\)')
    inline = re.compile(r'LaunchArgument\("(-[^"]+)"\)')
    flag = re.compile(r'Flag\(argument: "(-[^"]+)", title: "([^"]+)"')
    rows = {}
    decl_sites = set()
    for path in SWIFT:
        if path.startswith("Packages/Kit/LaunchArguments/") or "RepoGuards" in path:
            continue
        lines = read(path).split("\n")
        for i, line in enumerate(lines):
            m = decl.match(line)
            if m:
                name, arg = m.groups()
                site = dict(name=name, at=f"{path}:{i + 1}", package=target_of(path)[0])
                decl_sites.add(site["at"])
                row = rows.get(arg)
                if row is None or row["kind"] != "LaunchArgument":
                    rows[arg] = dict(arg=arg, name=name, decl=site["at"], doc=doc_above(lines, i),
                                     target=target_of(path)[1], kind="LaunchArgument", decls=[site])
                else:
                    # The same argument, declared again by another package
                    # (a declaration is internal to its module).
                    row["decls"].append(site)
                    row["doc"] = row["doc"] or doc_above(lines, i)
                continue
            for arg in inline.findall(line):
                if arg not in rows and not is_test(path):
                    rows[arg] = dict(arg=arg, name=None, decl=f"{path}:{i + 1}", doc=doc_above(lines, i),
                                     target=target_of(path)[1], kind="LaunchArgument (inline)", decls=[])
    dash = "Packages/Kit/LaunchArguments/Sources/LaunchArguments/DebugFlags.swift"
    for arg, title in flag.findall(read(dash)):
        row = rows.setdefault(arg, dict(arg=arg, name=None, decl=dash, doc="", target="LaunchArguments",
                                        kind="DebugFlags", decls=[]))
        row["dashboard"] = title
    # Readers: the typed reads in each declaring package, then any raw read
    # of the string (`DebugFlags.isOn("-x")`, `debugArgumentValue("-x")`),
    # which reads the argument without its declaration. A declaration line
    # is never a reader.
    for arg, row in rows.items():
        readers, test_readers, typed = set(), set(), set()
        for site in row["decls"]:
            scope = [p for p in SWIFT if target_of(p)[0] == site["package"]]
            pat = re.compile(r"\.\b" + re.escape(site["name"]) + r"\b")
            for path in scope:
                for i, line in enumerate(code(path).split("\n")):
                    ref = f"{path}:{i + 1}"
                    if ref in decl_sites or not pat.search(line):
                        continue
                    (test_readers if is_test(path) else readers).add(ref)
                    typed.add(ref)
        raw_pat = re.compile(r'"' + re.escape(arg) + r'"')
        for path in SWIFT:
            if path.startswith("Packages/Kit/LaunchArguments/"):
                continue
            text = code(path)
            if '"' + arg + '"' not in text:
                continue
            for i, line in enumerate(text.split("\n")):
                ref = f"{path}:{i + 1}"
                if ref in decl_sites or ref == row["decl"] or not raw_pat.search(line):
                    continue
                (test_readers if is_test(path) else readers).add(ref)
        row["raw_readers"] = sorted(r for r in readers if row["decls"] and r not in typed)
        row["readers"] = sorted(readers)
        row["test_readers"] = sorted(test_readers)
        row["declared_in"] = sorted({site["package"] for site in row["decls"]})
        # Context: the comment above the first reader.
        ctx = []
        for ref in row["readers"][:3]:
            path, line = ref.rsplit(":", 1)
            lines = read(path).split("\n")
            ctx.append(doc_above(lines, int(line) - 1))
        row["reader_doc"] = " | ".join(c for c in ctx if c)
    # Where each string is named: scripts, UI tests, tests, docs, comments.
    for path in TEXT:
        text = read(path)
        for arg, row in rows.items():
            if arg not in text:
                continue
            if not re.search(r"(?<![\w-])" + re.escape(arg) + r"(?![\w-])", text):
                continue
            if path == row["decl"].rsplit(":", 1)[0] or any(
                    path == site["at"].rsplit(":", 1)[0] for site in row["decls"]):
                continue
            if path.startswith("UITests/"):
                kind = "uitest"
            elif path.startswith(("Scripts/", ".github/", "Tools/")) or path.endswith((".sh", ".py", ".rb")):
                kind = "script"
            elif path.endswith(".xcscheme"):
                kind = "scheme"
            elif path.endswith(".md"):
                kind = "doc"
            elif "/Tests/" in path:
                kind = "test"
            elif path.endswith(".swift"):
                kind = "swift-comment-or-code"
            else:
                kind = "other"
            row.setdefault("named_in", {}).setdefault(kind, []).append(path)
    commits = first_commits(set(rows))
    for arg, row in rows.items():
        row["introduced"] = commits.get(arg, "")
        issues = set(ISSUE.findall(row["doc"] + " " + row.get("reader_doc", "") + " " + row["introduced"]))
        row["issues"] = sorted(issues, key=int)
        if not row["readers"]:
            row["auto_status"] = "dead (no reader outside tests)"
        elif DEV_TOOL.search(arg):
            row["auto_status"] = "dev tool?"
        else:
            row["auto_status"] = "review"
    return sorted(rows.values(), key=lambda r: (r["target"] or "", r["arg"]))


# ------------------------------------------------------------- declarations

DECL = re.compile(
    r"^\s*(?P<attrs>(?:@[\w.]+(?:\([^)]*\))?\s+)*)"
    r"(?P<mods>(?:(?:public|open|internal|private|fileprivate|package|final|static|class|override|"
    r"nonisolated|mutating|nonmutating|lazy|weak|unowned|dynamic|indirect|convenience|required|"
    r"isolated|consuming|borrowing|async)\s+)*)"
    r"(?P<kind>func|var|let|class|struct|enum|protocol|typealias|actor|case)\s+"
    r"(?P<name>`?[A-Za-z_]\w*`?)")

# Names UIKit, Foundation or Swift call for us: a method by one of these
# names is a protocol requirement or an override, not a call site.
FRAMEWORK = re.compile(
    r"^(tableView|collectionView|scrollView\w*|gestureRecognizer\w*|textField\w*|textView\w*|searchBar\w*|"
    r"navigationController|presentationController\w*|animationController\w*|interactionController\w*|"
    r"animateTransition|transitionDuration|animationEnded|startInteractiveTransition|interruptibleAnimator|"
    r"viewDid\w+|viewWill\w+|loadView|layoutSubviews|draw|traitCollectionDidChange|didMoveTo\w+|willMove\w+|"
    r"hitTest|point|sizeThatFits|intrinsicContentSize|prepareForReuse|apply|preferredLayoutAttributesFitting|"
    r"touches\w+|pressesBegan|pressesEnded|canBecomeFirstResponder|becomeFirstResponder|resignFirstResponder|"
    r"accessibility\w+|application\w*|scene\w*|windowScene|userNotificationCenter|urlSession|"
    r"encode|init|deinit|hash|description|debugDescription|makeIterator|next|body|makeUIView|"
    r"updateUIView|makeCoordinator|playerItem\w*|observeValue|contextMenuInteraction\w*|"
    r"pageViewController|picker\w*|documentPicker\w*|imagePickerController\w*|mapView|locationManager\w*|"
    r"audioPlayer\w*|audioRecorder\w*|metadataOutput|captureOutput|photoOutput|fileOutput|"
    r"containerViewWillLayoutSubviews|containerViewDidLayoutSubviews|frameOfPresentedViewInContainerView|"
    r"dismissalTransitionWillBegin|dismissalTransitionDidEnd|presentationTransitionWillBegin|"
    r"presentationTransitionDidEnd|adaptivePresentationStyle|sheetPresentationController\w*|"
    r"tabBarController|tabBar|splitViewController|editMenuInteraction\w*|dropInteraction\w*|"
    r"dragInteraction\w*|pointerInteraction\w*|largeContentViewerInteraction\w*|"
    r"responds|forwardingTarget|action|canPerformAction|target|copy|paste|cut|select|selectAll|delete|"
    r"main|run|callAsFunction|test\w*|setUp\w*|tearDown\w*|"
    r"numberOfSections|numberOfComponents|pickerView|webView|paymentAuthorization\w*|authorizationController|"
    r"presentationAnchor|productsRequest|paymentQueue|request|didReceive\w*|"
    r"dataSource|delegate|updateSearchResults|willPresentSearchController|didPresentSearchController|"
    r"willDismissSearchController|didDismissSearchController|presentSearchController|"
    r"position|contentOffset|shouldInvalidateLayout\w*|layoutAttributes\w*|prepare|"
    r"invalidateLayout|finalizeCollectionViewUpdates|targetContentOffset|initialLayoutAttributes\w*|"
    r"finalLayoutAttributes\w*|collectionViewContentSize|layer|layerClass|action\w*ForLayer|"
    r"display|drawInContext|needsDisplay|preferredStatusBar\w*|prefersStatusBarHidden|"
    r"prefersHomeIndicatorAutoHidden|childFor\w+|supportedInterfaceOrientations|"
    r"preferredInterfaceOrientationForPresentation|shouldAutorotate|overrideTraitCollection|"
    r"updateViewConstraints|updateConstraints|viewSafeAreaInsetsDidChange|safeAreaInsetsDidChange|"
    r"tintColorDidChange|didAddSubview|willRemoveSubview|layoutMarginsDidChange|"
    r"contentScrollView|setNeedsUpdateContentUnavailableConfiguration|updateContentUnavailableConfiguration|"
    r"updateConfiguration|updateProperties|cellForItem|supplementaryView|"
    r"glyph|metal\w*|mtkView|renderer\w*|session\w*|player\w*|avPlayer\w*|resourceLoader|"
    r"speechSynthesizer|speechRecognizer|spatial\w*|interaction\w*|keyCommands|"
    r"focusItems|shouldUpdateFocus|didUpdateFocus|preferredFocusEnvironments)$")


def decls():
    """Declarations whose name no non-test Swift file outside their own line names."""
    # Word index over code (comments stripped) of every non-generated Swift file.
    words_src = collections.Counter()
    words_test = collections.Counter()
    for path in SWIFT:
        if GENERATED.search(path):
            continue
        counter = words_test if is_test(path) else words_src
        counter.update(re.findall(r"[A-Za-z_]\w*", code(path)))
    # Selectors, key paths and strings in .plist/.storyboard name things too.
    others = collections.Counter()
    for path in FILES:
        if path.endswith((".plist", ".storyboard", ".xib", ".entitlements")):
            others.update(re.findall(r"[A-Za-z_]\w*", read(path)))
    candidates = []
    for path in SWIFT:
        if GENERATED.search(path) or is_test(path) or path.startswith("dev/"):
            continue
        pkg, target, _ = target_of(path)
        if pkg is None:
            continue
        src = code(path).split("\n")
        raw = read(path).split("\n")
        for i, line in enumerate(src):
            m = DECL.match(line)
            if not m:
                continue
            name = m.group("name").strip("`")
            kind, mods, attrs = m.group("kind"), m.group("mods"), m.group("attrs")
            if name in ("_", "body", "id", "rawValue", "allCases", "hashValue", "description"):
                continue
            if "override" in mods or "@objc" in attrs or "@IBAction" in attrs or "@IBOutlet" in attrs \
                    or "@main" in attrs or "@NSManaged" in attrs:
                continue
            if kind == "func" and FRAMEWORK.match(name):
                continue
            # The declaration itself counts once; enum `case a, b` counts each.
            own = len(re.findall(r"\b" + re.escape(name) + r"\b", line))
            used_src = words_src[name] - own
            if used_src > 0 or others[name] > 0:
                continue
            candidates.append(dict(
                package=pkg, target=target, kind=kind, name=name, at=f"{path}:{i + 1}",
                test_uses=words_test[name], line=raw[i].strip()[:160]))
    return candidates


# ------------------------------------------------------------------- assets

def to_camel(name):
    parts = re.split(r"[^A-Za-z0-9]+", name)
    parts = [p for p in parts if p]
    if not parts:
        return name
    return parts[0][:1].lower() + parts[0][1:] + "".join(p[:1].upper() + p[1:] for p in parts[1:])


def assets():
    """Asset-catalog entries and bundled media whose name no code names."""
    entries = []
    for path in FILES:
        m = re.search(r"([^/]+\.xcassets)/(.*?)([^/]+)\.(imageset|colorset|symbolset|dataset|appiconset)/Contents\.json$",
                      path)
        if m:
            entries.append((m.group(1), m.group(2), m.group(3), m.group(4), path))
    blob_files = [p for p in FILES if p.endswith((".swift", ".plist", ".json", ".strings", ".pbxproj", ".storyboard",
                                                  ".xib", ".py", ".sh"))
                  and ".xcassets/" not in p]
    corpus = "\n".join(read(p) for p in blob_files if not GENERATED.search(p))
    corpus_code = "\n".join(code(p) if p.endswith(".swift") else read(p)
                            for p in blob_files if not GENERATED.search(p))
    out = []
    for catalog, folder, name, kind, path in entries:
        if kind == "appiconset":
            continue
        literal = '"' + name + '"' in corpus_code
        # Generated asset symbols (ImageResource / ColorResource): `.camelName`.
        symbol = re.search(r"\." + re.escape(to_camel(name)) + r"\b", corpus_code) is not None
        # A name built at run time: a prefix in a literal (`"core.\(x)"`, `"flag_" + code`).
        prefix_hit = False
        for cut in range(len(name) - 1, 2, -1):
            if name[cut] in "._-" and re.search(r'"' + re.escape(name[:cut + 1]) + r'\\\(', corpus_code):
                prefix_hit = True
                break
        out.append(dict(catalog=catalog, folder=folder, name=name, kind=kind, path=path,
                        literal=literal, symbol=symbol, dynamic_prefix=prefix_hit,
                        in_comment_only=(not literal and not symbol and name in corpus)))
    media = []
    for path in FILES:
        if re.search(r"\.(mp3|m4a|wav|caf|aiff|mp4|mov|m4v|gif|webp|lottie|ttf|otf)$", path, re.I) \
                and not path.startswith("dev/"):
            base = os.path.basename(path)
            stem = os.path.splitext(base)[0]
            hit = ('"' + stem + '"' in corpus_code) or ('"' + base + '"' in corpus_code)
            media.append(dict(path=path, named=hit))
    return dict(assets=out, media=media)


# ------------------------------------------------------------------ strings

def strings():
    path = "App/Resources/en.lproj/Localizable.strings"
    keys = re.findall(r'^\s*"((?:[^"\\]|\\.)*)"\s*=', read(path), re.M)
    swift_code = "\n".join(code(p) for p in SWIFT if not GENERATED.search(p))
    unused = [k for k in keys if '"' + k + '"' not in swift_code]
    return dict(file=path, keys=len(keys), unused=unused)


# ----------------------------------------------------------------- fixtures

def fixtures():
    """Bundled JSON and data fixtures whose file name no Swift code names."""
    swift_code = "\n".join(code(p) for p in SWIFT if not GENERATED.search(p))
    out = []
    for path in FILES:
        if not re.search(r"/(Resources|Fixtures|Mocks|MockData|Seed)/", path):
            continue
        if not path.endswith((".json", ".txt", ".csv", ".plist", ".geojson", ".pb", ".bin")):
            continue
        if ".xcassets/" in path:
            continue
        base = os.path.basename(path)
        stem = os.path.splitext(base)[0]
        named = ('"' + stem + '"' in swift_code) or ('"' + base + '"' in swift_code)
        out.append(dict(path=path, named=named))
    return out


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    table = {"launch-args": launch_args, "decls": decls, "assets": assets, "strings": strings,
             "fixtures": fixtures}
    if command not in table:
        sys.exit("usage: dead_code_scan.py launch-args|decls|assets|strings|fixtures")
    json.dump(table[command](), sys.stdout, indent=1, ensure_ascii=False)
    sys.stdout.write("\n")
