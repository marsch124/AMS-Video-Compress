#!/usr/bin/env python3
"""The moments of the pull-the-plug test. Called by plug-test.sh: <scratch folder> <the app's program> <its settings name> [moment ...]

For each moment: fresh folder -> the app is started hidden with `-die:<moment>` and ends itself there -> it is started
again without it, with `-keepqueue` (so it reads its notes and clears up as the real app does) -> the disk is looked at.
"""
import json, os, plistlib, re, shutil, signal, subprocess, sys, time

SCRATCH, EXE, DOMAIN = sys.argv[1], sys.argv[2], sys.argv[3]
ONLY = sys.argv[4:]
FFPROBE = shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"
KEEP = os.environ.get("PLUG_KEEP") == "1"
FIRST_WAIT, AGAIN_WAIT = 420, 600          # seconds; a busy Mac is slow, but never endless
TRASH = os.path.expanduser("~/.Trash")
TEMP = subprocess.run(["getconf", "DARWIN_USER_TEMP_DIR"], capture_output=True, text=True).stdout.strip()
HEIGHT = {"memory": 720, "send": 540}      # the short side of the two sizes the test makes

# What each moment needs. `die`: the moment, and which time it is reached. `first` / `again`: launch words of the two starts.
MOMENTS = [
    dict(name="half",    group="making",   first=["-open:queue", "-two"], again=["-two"]),
    dict(name="size2",   group="making",   first=["-open:queue"], sizes="memory,send"),
    dict(name="made",    group="saving",   first=["-open:queue"], die="made:2"),
    dict(name="hidden",  group="saving",   first=["-open:queue"]),
    dict(name="moved",   group="saving",   first=["-open:queue"], die="moved:2"),
    dict(name="queued",  group="saving",   first=["-open:queue"], die="queued:2", second=True),
    dict(name="copy",    group="saving",   first=["-open:queue"], second=True),
    dict(name="copied",  group="saving",   first=["-open:queue"], second=True),
    dict(name="kept",    group="removing", first=["-open:remove", "-keepold"], again=["-open:remove", "-keepold"], removes="kept"),
    dict(name="one",     group="removing", first=["-open:remove", "-keepold"], again=["-open:remove", "-keepold"], removes="kept"),
    dict(name="removed", group="removing", first=["-open:remove"], again=["-open:remove"], removes="trash"),
    dict(name="renamed", group="renaming", first=["-open:name-run"], die="renamed:2", again=["-open:remove", "-keepold"], removes="kept", renamed=True),
]


def probe(path):
    """Seconds and height of a video; None when it does not open."""
    r = subprocess.run([FFPROBE, "-v", "error", "-show_entries", "format=duration:stream=codec_type,height", "-of", "json", path], capture_output=True, text=True)
    try:
        j = json.loads(r.stdout)
        h = [s.get("height") for s in j["streams"] if s.get("codec_type") == "video"]
        return float(j["format"]["duration"]), (h[0] if h else 0)
    except Exception:
        return None


def paths(x):
    """Every "path" inside a note, however deep."""
    if isinstance(x, dict):
        return [v for k, v in x.items() if k == "path" and isinstance(v, str)] + [p for v in x.values() for p in paths(v)]
    if isinstance(x, list):
        return [p for v in x for p in paths(v)]
    return []


def note(folder, name):
    """A note of the app; (value, problem)."""
    f = os.path.join(folder, name + "-demo.json")
    if not os.path.exists(f):
        return None, None
    try:
        with open(f) as h:
            return json.load(h), None
    except Exception as e:
        return None, f"the note {name} cannot be read ({e})"


def settings():
    r = subprocess.run(["defaults", "export", DOMAIN, "-"], capture_output=True)
    try:
        return plistlib.loads(r.stdout)
    except Exception:
        return {}


def visible(folder):
    return sorted(n for n in os.listdir(folder) if not n.startswith(".")) if os.path.isdir(folder) else []


def hidden(folder):
    return sorted(n for n in os.listdir(folder) if n.startswith(".") and n not in (".DS_Store", ".localized")) if os.path.isdir(folder) else []


with open(os.path.join(os.path.dirname(os.path.dirname(EXE)), "Info.plist"), "rb") as _h:
    APPNAME = plistlib.load(_h)["CFBundleName"]   # the name the test's copy runs under: the Mac names the engine's folders after it


def rooms():
    """The folders in the Mac's temporary folder in which the engine of this test's copy writes a new video."""
    d = os.path.join(TEMP, "TemporaryItems")
    return sorted(n for n in os.listdir(d) if n.startswith("NSIRD_" + APPNAME + "_")) if os.path.isdir(d) else []


def in_trash(olds):
    """The test's own invented videos in the Trash: {inode: [paths]}. One counts only when everything fits: it is the very
    file the test made (its number on the disk), under its invented name (the Trash may add the time to a name that is
    taken), with the weight and the day the test wrote down. Nothing else in the Trash is ever looked at more closely."""
    mine = {v[2]: (n, v) for n, v in olds.items()}
    out = {}
    for e in os.scandir(TRASH):
        try:
            s = e.stat(follow_symlinks=False)
        except OSError:
            continue
        if s.st_ino not in mine:
            continue
        n, v = mine[s.st_ino]
        if e.name.startswith(n[:-4]) and e.name.endswith(".mov") and s.st_size == v[0] and abs(s.st_mtime - v[3]) < 1:
            out.setdefault(s.st_ino, []).append(e.path)
    return out


TRASHED = [0, 0]   # how many invented videos the test's app put into the Trash, and how many the test could not take out again


def start(m, folder, words, log):
    v = os.path.join(folder, "videos")
    a = [EXE, "-ApplePersistenceIgnoreState", "YES", "-quiet", "-demo:" + v, "-inbox:" + os.path.join(folder, "box"), "-keepqueue", "-sizes:" + m.get("sizes", "memory")]
    if m.get("second"):
        a.append("-second:" + os.path.join(folder, "second"))
    return subprocess.Popen(a + words, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)


def stop(p):
    """Only the copy this test started, by its own number."""
    if p.poll() is None:
        p.send_signal(signal.SIGTERM)
        try:
            p.wait(8)
        except subprocess.TimeoutExpired:
            p.kill(); p.wait(8)


def run(m):
    name = m["name"]
    folder = os.path.join(SCRATCH, name)
    shutil.rmtree(folder, ignore_errors=True)
    videos, new, tmp, second = (os.path.join(folder, x) for x in ("videos", "videos-new", "videos-tmp", "second"))
    notes = os.path.join(folder, "box-app", "AMSVideoCompress")
    for d in (videos, second, os.path.join(folder, "box")):
        os.makedirs(d)
    olds = {}   # name -> (bytes, seconds, inode, day)
    for n in sorted(os.listdir(os.path.join(SCRATCH, "clips"))):
        shutil.copy2(os.path.join(SCRATCH, "clips", n), os.path.join(videos, n))
        s = os.stat(os.path.join(videos, n))
        olds[n] = (s.st_size, probe(os.path.join(videos, n))[0], s.st_ino, s.st_mtime)
    sizes = m.get("sizes", "memory").split(",")
    rooms_before = set(rooms())
    faults = []

    # First start: the app ends itself at the moment.
    with open(os.path.join(folder, "first.log"), "w") as log:
        p = start(m, folder, m["first"] + ["-die:" + m.get("die", name)], log)
        try:
            p.wait(FIRST_WAIT)
        except subprocess.TimeoutExpired:
            stop(p)
            return [f"the moment was not reached in {FIRST_WAIT} seconds, so nothing was tested"]
    pulled = "PLUG pulled at " + name in open(os.path.join(folder, "first.log"), errors="replace").read()
    if p.returncode != -signal.SIGKILL or not pulled:
        return [f"the app ended by itself before the moment (it left with {p.returncode}); see first.log"]
    with open(os.path.join(folder, "after-pull.txt"), "w") as h:   # what a power cut would have left, for whoever reads a failure
        q, _ = note(notes, "queue")
        h.write("queue: " + ", ".join(f"{j.get('name')}={j.get('state')}" for j in (q or [])) + "\n")
        for label, d in (("videos", videos), ("new", new), ("temporary", tmp), ("second", second), ("notes", notes)):
            h.write(f"{label}: {visible(d) + hidden(d)}\n")
        h.write(f"engine rooms: {sorted(set(rooms()) - rooms_before)}\nsettings: {sorted(settings().keys())}\n")

    # Second start: no `-die`. It reads its notes again and goes on; the test waits until the queue stands still.
    begun = time.time()
    expected_new = len(olds) * len(sizes)
    with open(os.path.join(folder, "again.log"), "w") as log:
        p = start(m, folder, ["-none"] + m.get("again", []), log)
        still_since, stuck = None, None
        while True:
            time.sleep(1)
            if p.poll() is not None:
                faults.append(f"the app ended by itself after the restart (it left with {p.returncode}); see again.log")
                break
            if time.time() - begun > AGAIN_WAIT:
                stuck = True
                break
            q, bad = note(notes, "queue")
            f = os.path.join(notes, "queue-demo.json")
            if q is None or bad or not os.path.exists(f) or os.path.getmtime(f) < begun:
                # (A queue that needs no change after the restart is not written again: after a good while it counts as it is.)
                if time.time() - begun < 60:
                    continue
                q = q or []
            busy = [j for j in q if j.get("state") in ("waiting", "running")]
            if busy:
                still_since = None
                continue
            done = True
            if m.get("removes"):
                done = not q   # the card about the old videos is answered: its run has left the queue
            if m.get("second") and len(visible(second)) < expected_new:
                done = False
            still_since = still_since or time.time()
            # Everything asked for is there (and a few seconds for the small notes), or nothing has moved for a minute.
            if (done and time.time() - still_since > 5) or time.time() - still_since > 60:
                break
        stop(p)
    time.sleep(1)

    # --- What is on the disk now ---
    q, bad = note(notes, "queue")
    q = q or []
    if bad: faults.append(bad)
    if stuck:
        faults.append(f"the queue did not come to rest in {AGAIN_WAIT} seconds after the restart")
    # The notes still open.
    aside = [n for n in (os.listdir(notes) if os.path.isdir(notes) else []) if ".unreadable-" in n]
    if aside: faults.append("notes were set aside as unreadable: " + ", ".join(aside))
    loaded = {}
    for n in ("made", "kept", "history", "gone", "second-owed", "ticks", "trouble"):
        loaded[n], bad = note(notes, n)
        if bad: faults.append(bad)
    running = [j.get("name") for j in q if j.get("state") in ("running", "waiting")]
    if running: faults.append("the queue shows as not finished: " + ", ".join(map(str, running)))
    failed = [f"{j.get('name')} ({j.get('note')})" for j in q if j.get("state") in ("failed", "skipped")]
    if failed: faults.append("the queue could not make: " + ", ".join(failed))

    # Nothing twice: each size of each old video exactly once, and whole.
    made = {}   # (old name, size) -> [files]
    for n in visible(new):
        f = os.path.join(new, n)
        got = probe(f)
        if got is None:
            faults.append(f"the new video “{n}” does not open"); continue
        old = min(olds, key=lambda o: abs(olds[o][1] - got[0]))
        if abs(olds[old][1] - got[0]) > 0.3:
            faults.append(f"the new video “{n}” is {got[0]:.1f} s long; no old video is ({', '.join(f'{v[1]:.1f}' for v in olds.values())} s): it is not whole"); continue
        size = min(HEIGHT, key=lambda s: abs(HEIGHT[s] - got[1]))
        if abs(os.path.getmtime(f) - olds[old][3]) > 2: faults.append(f"the new video “{n}” does not carry the day of its old video")
        made.setdefault((old, size), []).append(n)
    for old in olds:
        for s in sizes:
            l = made.get((old, s), [])
            if len(l) > 1: faults.append(f"“{old}” was made {len(l)} times in {s}: " + ", ".join(l))
            if len(l) == 0: faults.append(f"“{old}” has no new video in {s}")
    twins = [n for n in visible(new) if re.search(r" \d+\.mov$", n)]
    if twins: faults.append("a new video has a twin with a number: " + ", ".join(twins))

    # Nothing lost: every old video is where it belongs, whole, exactly once.
    kept_folder = os.path.join(notes, "Kept-demo")
    kept_files = {}
    for d in (os.listdir(kept_folder) if os.path.isdir(kept_folder) else []):
        for n in visible(os.path.join(kept_folder, d)):
            kept_files.setdefault(n, []).append(os.path.join(kept_folder, d, n))
    try:
        trashed = in_trash(olds)
    except OSError as e:
        trashed = {}
        if m.get("removes") == "trash": faults.append(f"the test could not look into the Trash ({e.strerror})")
    for old, (size, seconds, inode, _) in olds.items():
        here = [os.path.join(videos, old)] if os.path.exists(os.path.join(videos, old)) else []
        k, t = kept_files.get(old, []), trashed.get(inode, [])
        everywhere = here + k + t
        if not everywhere:
            faults.append(f"the old video “{old}” is gone: not in its folder, not in the app’s keeping, not in the Trash"); continue
        if len(everywhere) > 1: faults.append(f"the old video “{old}” is there {len(everywhere)} times")
        got = probe(everywhere[0])
        if os.path.getsize(everywhere[0]) != size or got is None or abs(got[0] - seconds) > 0.05:
            faults.append(f"the old video “{old}” is not whole any more")
        wanted = m.get("removes")
        if not wanted and not here: faults.append(f"the old video “{old}” left its folder though nobody asked for that")
        if wanted and here: faults.append(f"the old video “{old}” is still in its folder after its removal was asked for twice")
        if wanted == "kept" and t: faults.append(f"the old video “{old}” went to the Trash, not into the app’s keeping")
        if wanted and not here and not all(made.get((old, s)) for s in sizes): faults.append(f"the old video “{old}” was removed without a whole new video in its place")
    if m.get("removes") == "kept":
        listed = sorted(k.get("name") for k in (loaded["kept"] or []))
        lying = sorted(n for n, l in kept_files.items() for _ in l)
        if listed != lying: faults.append(f"the list of kept old files ({len(listed)}) does not match the files in the app’s keeping ({len(lying)})")
        blind = [k.get("name") for k in (loaded["kept"] or []) if not k.get("from")]
        if blind: faults.append("a kept old file no longer knows the folder it came from: " + ", ".join(blind))
    if m.get("removes") == "trash":
        g = loaded["gone"] or []
        if len(g) != len(olds): faults.append(f"the list of removed old videos has {len(g)} lines for {len(olds)} removed videos")
    if m.get("removes"):
        if q: faults.append("the question about the old videos is still open after it was answered twice")
        h = [v for r in (loaded["history"] or []) for v in r.get("videos", [])]
        unsaid = [v.get("name") for v in h if v.get("oldRemoved") is None]
        if unsaid: faults.append("the History does not say that the old video was removed: " + ", ".join(map(str, unsaid)))

    # The small notes know every new video, once.
    h = [v for r in (loaded["history"] or []) for v in r.get("videos", [])]
    if len(h) != expected_new or len({v.get("id") for v in h}) != len(h):
        faults.append(f"the History has {len(h)} lines for {expected_new} new videos")
    noted = loaded["made"] or []
    if len(noted) != expected_new:
        faults.append(f"the note of new videos has {len(noted)} lines for {expected_new} new videos")
    if not m.get("renamed"):
        lost = [n for n in visible(new) if os.path.join(new, n) not in set(paths(noted))]
        if lost: faults.append("the note of new videos does not know: " + ", ".join(lost))
    if m.get("renamed"):
        # The queue is gone by now (the old videos were removed): the History is what still tells the names.
        names = sorted(str(v.get("name")) for v in h)
        files = sorted(n[:-4] for n in visible(new))
        if names != files: faults.append(f"the app’s names ({', '.join(names)}) are not the names of the files ({', '.join(files)})")

    # Second copies: one of each, whole.
    if m.get("second"):
        copies = visible(second)
        if sorted(copies) != sorted(visible(new)): faults.append(f"second copies: {len(copies)} for {len(visible(new))} new videos ({', '.join(copies) or 'none'})")
        for n in copies:
            if os.path.exists(os.path.join(new, n)) and os.path.getsize(os.path.join(new, n)) != os.path.getsize(os.path.join(second, n)): faults.append(f"the second copy of “{n}” is not whole")
        if loaded["second-owed"]: faults.append(f"{len(loaded['second-owed'])} second copies are still owed")

    # Nothing left lying around.
    for label, d in (("the folder for new files", new), ("the folder for second copies", second), ("the folder of the old videos", videos)):
        if hidden(d): faults.append(f"half files in {label}: " + ", ".join(hidden(d)))
    if visible(tmp) + hidden(tmp): faults.append("left in the app’s temporary folder: " + ", ".join(visible(tmp) + hidden(tmp)))
    left = sorted(set(rooms()) - rooms_before)
    if left: faults.append("the engine’s half-written video was left in the Mac’s temporary folder: " + ", ".join(left))
    s = settings()
    if s.get("saving"): faults.append(f"{len(s['saving'])} marks “being saved” were left in the settings")
    if s.get("halves"): faults.append("marks of half files were left in the settings")

    # The test's own invented videos leave the Trash again; rooms it left are cleared so the next moment starts clean.
    for l in trashed.values():
        for f in l:
            TRASHED[0] += 1
            try: os.remove(f)
            except OSError: TRASHED[1] += 1
    for r in left: shutil.rmtree(os.path.join(TEMP, "TemporaryItems", r), ignore_errors=True)
    subprocess.run(["defaults", "delete", DOMAIN], capture_output=True)
    diary = [t.get("what") for t in (loaded["trouble"] or [])]
    if diary:
        with open(os.path.join(folder, "diary.txt"), "w") as h2: h2.write("\n".join(map(str, diary)) + "\n")
    if not faults and not KEEP:
        shutil.rmtree(folder, ignore_errors=True)
    return faults


def main():
    todo = [m for m in MOMENTS if not ONLY or m["name"] in ONLY]
    unknown = [n for n in ONLY if n not in [m["name"] for m in MOMENTS]]
    if unknown or not todo:
        print("PLUG cannot run: no such moment: " + ", ".join(unknown)); return 2
    passed = 0
    for m in todo:
        t = time.time()
        try:
            faults = run(m)
        except Exception as e:   # the test itself broke: that is a failure, never a pass
            faults = [f"the test itself broke ({type(e).__name__}: {e})"]
        if faults:
            print(f"PLUG {m['name']} FAIL: " + "; ".join(faults), flush=True)
        else:
            passed += 1
            print(f"PLUG {m['name']} ok", flush=True)
        sys.stderr.write(f"     ({m['group']}, {time.time() - t:.0f} s)\n")
    if TRASHED[0]:
        sys.stderr.write(f"     (Trash: the moment “removed” put {TRASHED[0]} invented videos there; the test took them out again, {TRASHED[1]} left)\n")
    print(f"PLUG {passed} of {len(todo)} passed")
    return 0 if passed == len(todo) else 1


sys.exit(main())
