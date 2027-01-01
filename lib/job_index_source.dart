/// Python sent to the selected provider shell for a confirmed index operation.
/// Only the remote Python interpreter runs this command. Keep it in the signed
/// client with the other shell commands, never as a standalone script asset.
const jobIndexSource = r'''"""Read-only traversal with a private, atomically published SQLite folder index."""

import concurrent.futures
import contextlib
import fcntl
import hashlib
import itertools
import json
import os
import queue
import re
import sqlite3
import stat
import threading
import time
import uuid
from pathlib import Path

INDEX = ".ucloud_index"
SUMMARY = "summary.json"
FORMAT = "dfm-ucloud-folders-2"
NAMES = re.compile(r"folders-[a-f0-9]{32}\.sqlite")
CHUNK = 2048


def report(**data):
    print("UCINDEX " + json.dumps(data, separators=(",", ":")), flush=True)


def valid_name(name):
    return (
        isinstance(name, bytes)
        and name not in (b"", b".", b"..")
        and b"/" not in name
        and b"\0" not in name
    )


def readonly(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError("Unsafe database")
    db = sqlite3.connect(
        path.as_uri() + "?mode=ro&immutable=1", uri=True, check_same_thread=False
    )
    db.execute("pragma trusted_schema=off")
    db.execute("pragma query_only=on")
    db.execute("pragma cache_size=-8192")
    db.execute("pragma mmap_size=2147483648")
    return db


class IncompatibleIndex(ValueError):
    pass


def previous(folder, *, replacing=False):
    summary = folder / SUMMARY
    if not os.path.lexists(summary):
        return None
    if (
        summary.is_symlink()
        or not summary.is_file()
        or summary.stat().st_size > 4194304
    ):
        raise ValueError("Invalid summary")
    data = json.loads(summary.read_bytes())
    if not NAMES.fullmatch(data["database"]):
        raise ValueError("Foreign index")
    if data.get("format") != FORMAT:
        # A confirmed full rebuild can retire owned filenames, never reuse
        # incompatible totals, boundaries or progress.
        if replacing and data.get("format") == "dfm-ucloud-folders-1":
            return {
                "database": data["database"],
                "retire": {page_name(row[2]) for row in data.get("pages", [])},
            }
        raise IncompatibleIndex()
    if (
        data.get("pageVersion") != 1
        or not isinstance(data.get("pages"), list)
        or not data["pages"]
    ):
        raise IncompatibleIndex()
    for part in data["pages"]:
        if not isinstance(part, list) or len(part) != 5:
            raise IncompatibleIndex()
        page_name(part[2])
    return data


PROGRESS = "progress.sqlite"
STAGE = "building.sqlite"
TEMP = "publishing.tmp"


def now_ms():
    return time.time_ns() // 1_000_000


class Checkpoint:
    """Completed direct listings form a durable traversal frontier."""

    def __init__(self, db, root, minutes, reset):
        self.db = db
        self.lock = threading.Lock()
        self.start = now_ms()
        self.cutoff = self.start - minutes * 60000
        self.offset = len(bytes(root))
        self.pending = 0
        self.last = time.monotonic()
        db.executescript("""
          pragma trusted_schema=off;
          pragma synchronous=full;
          pragma journal_mode=delete;
          create table if not exists publication(previous text, upcoming text);
          create table if not exists listings(
            key blob primary key, at integer, ino blob, mtime integer, ctime integer,
            direct integer, files integer, children blob) without rowid;
        """)
        if reset:
            db.execute("delete from listings")
        db.commit()
        self.resuming = (
            db.execute("select 1 from listings limit 1").fetchone() is not None
        )

    def key(self, node):
        return hashlib.sha256(node.path[self.offset :]).digest()

    def lookup(self, node):
        if not self.resuming:
            return None
        with self.lock:
            row = self.db.execute(
                "select at,ino,mtime,ctime,direct,files,children from listings where key=?",
                (self.key(node),),
            ).fetchone()
        if not row or not self.cutoff <= row[0] <= self.start or row[1:4] != node.stamp:
            return None
        node.direct, node.files = row[4:6]
        node.reused = True
        return row[6].split(b"\0") if row[6] else []

    def save(self, node, names):
        with self.lock:
            self.db.execute(
                "insert or replace into listings values(?,?,?,?,?,?,?,?)",
                (
                    self.key(node),
                    now_ms(),
                    *node.stamp,
                    node.direct,
                    node.files,
                    b"\0".join(names),
                ),
            )
            self.pending += 1
            if self.pending >= 8192 or time.monotonic() - self.last >= 5:
                self.db.commit()
                self.pending = 0
                self.last = time.monotonic()


class Node:
    def __init__(self, ident, path, parent):
        self.ident, self.path, self.parent = ident, path, parent
        self.direct = self.files = self.total = self.count = self.waiting = 0
        self.folders = 1
        self.closed = self.reused = False
        self.iterator = None

    def entries(self, progress, device, stopped):
        info = os.stat(self.path, follow_symlinks=False)
        if not stat.S_ISDIR(info.st_mode) or info.st_dev != device:
            raise ValueError("Mount boundary")
        self.stamp = (
            info.st_ino.to_bytes(8, "big"),
            info.st_mtime_ns,
            info.st_ctime_ns,
        )
        saved = progress.lookup(self)
        if saved is not None:
            for name in saved:
                if not valid_name(name) or (not self.parent and name == INDEX.encode()):
                    raise ValueError("Bad checkpoint path")
                yield name
            return
        names = []
        with os.scandir(self.path) as entries:
            for entry in entries:
                if stopped.is_set():
                    return
                if self.parent is None and entry.name == INDEX.encode():
                    continue
                if entry.is_symlink():
                    continue
                if entry.is_dir(follow_symlinks=False):
                    names.append(entry.name)
                    yield entry.name
                elif entry.is_file(follow_symlinks=False):
                    s = entry.stat(follow_symlinks=False)
                    if stat.S_ISREG(s.st_mode) and s.st_dev == device:
                        self.direct += s.st_size
                        self.files += 1

        progress.save(self, names)


def build(root, progress, stage, workers):
    # A parent retains counters, never a list of its completed children.
    ids = itertools.count(1)
    device = root.stat().st_dev
    head = Node(next(ids), bytes(root), None)
    work = [head]
    pending = queue.Queue(64)
    lock = threading.Condition()
    stopped = threading.Event()
    active = finished = reused = files = 0
    started = time.monotonic()

    def emit(rows):
        if not rows:
            return
        while not stopped.is_set():
            try:
                pending.put(rows, timeout=1)
                return
            except queue.Full:
                pass

    def worker():
        nonlocal active, finished, reused, files
        rows = []
        # A large directory's continuation may move between workers. Each
        # active iterator is owned by just one worker at a time.
        while True:
            with lock:
                while not work and active and not stopped.is_set():
                    lock.wait(1)
                if stopped.is_set() or not work:
                    break
                node = work.pop()
                active += 1
            if node.iterator is None:
                node.iterator = node.entries(progress, device, stopped)
            chunk = list(itertools.islice(node.iterator, CHUNK))
            more = len(chunk) == CHUNK
            with lock:
                if more:
                    work.append(node)
                node.waiting += len(chunk)
                for name in chunk:
                    work.append(Node(next(ids), node.path + b"/" + name, node))
                if not more:
                    node.closed = True
                    node.iterator = None
                    finished += 1
                    reused += int(node.reused)
                    files += node.files
                while node.closed and not node.waiting:
                    node.total += node.direct
                    node.count += node.files
                    parent = node.parent
                    rows.append(
                        (
                            node.ident,
                            parent.ident if parent else 0,
                            os.path.basename(node.path) if parent else b"",
                            *node.stamp,
                            node.direct,
                            node.files,
                            node.total,
                            node.count,
                            node.folders,
                        )
                    )
                    if not parent:
                        break
                    parent.waiting -= 1
                    parent.total += node.total
                    parent.count += node.count
                    parent.folders += node.folders
                    node = parent
                active -= 1
                lock.notify(max(1, len(chunk)))
                if not active and not work:
                    lock.notify_all()
            if len(rows) >= 1024:
                emit(rows)
                rows = []
        emit(rows)

    def run():
        try:
            worker()
        except BaseException:
            stopped.set()
            raise

    with contextlib.closing(sqlite3.connect(stage)) as db:
        db.executescript("""pragma journal_mode=off; pragma synchronous=off;
        pragma cache_size=-131072; pragma temp_store=memory;
        create table folders(id integer primary key,parent integer,name blob,
          ino blob,mtime integer,ctime integer,direct integer,files integer,
          total integer,count integer,folders integer);""")
        last = started
        with concurrent.futures.ThreadPoolExecutor(workers) as pool:
            try:
                tasks = [pool.submit(run) for _ in range(workers)]
                while not all(t.done() for t in tasks) or not pending.empty():
                    try:
                        rows = pending.get(timeout=0.25)
                    except queue.Empty:
                        rows = []
                    db.executemany(
                        "insert into folders values(?,?,?,?,?,?,?,?,?,?,?)", rows
                    )
                    now = time.monotonic()
                    if now - last >= 15:
                        report(
                            seconds=int(now - started),
                            folders=finished,
                            files=files,
                            reused=reused,
                        )
                        last = now
                    if stopped.is_set():
                        break
                for task in tasks:
                    task.result()
            finally:
                stopped.set()
        if (
            not head.closed
            or head.waiting
            or head.folders != finished
            or head.count != files
        ):
            raise ValueError("Incomplete tree")
        report(phase="verifying", folders=finished, files=files, reused=reused)
        db.execute("create unique index children on folders(parent,name)")
        db.commit()
        check = db.execute(
            "select count(*),sum(direct),sum(files) from folders"
        ).fetchone()
        if check != (head.folders, head.total, head.count) or db.execute(
            "pragma quick_check"
        ).fetchone() != ("ok",):
            raise ValueError("Verification failed")
        return head.total, head.count, head.folders, reused


def children(db, ident, limit=4096):
    items = []
    for name, size, count, folders in db.execute(
        "select name,total,count,folders from folders where parent=? order by name limit ?",
        (ident, limit),
    ):
        if not valid_name(name):
            raise ValueError("Invalid folder")
        try:
            items.append([name.decode(), size, count, folders])
        except UnicodeDecodeError:
            continue
    return items


# Stable subtree pages for Files clients. No job IDs, timestamps or SQLite
# row numbers in payloads: independent traversals produce identical content.
PAGE_TARGET = 16 << 20
WIRE_LIMIT = 8 << 20
PART = re.compile(r"tree-[0-9a-f]{64}\.gz")


def page_name(digest):
    name = f"tree-{digest}.gz"
    if not PART.fullmatch(name):
        raise ValueError("Invalid partition")
    return name


def subtree_rows(db):
    def descendants(ident, prefix):
        for child, raw, size, files, dirs in db.execute(
            "select id,name,total,count,folders from folders "
            "where parent=? and folders>1 order by name",
            (ident,),
        ):
            try:
                name = raw.decode()
            except UnicodeDecodeError:
                continue
            yield child, prefix + name, size, files, dirs

    top = db.execute("select total,count,folders from folders where id=1").fetchone()
    stack = [iter([(1, "", *top)])]
    while stack:
        node = next(stack[-1], None)
        if node is None:
            stack.pop()
            continue
        ident, path, size, files, dirs = node
        cursor = db.execute(
            "select name,total,count,folders from folders where parent=? order by name",
            (ident,),
        )
        more = False
        while True:
            batch = cursor.fetchmany(1024)
            if not batch and more:
                break
            children = []
            for name, total, count, folders in batch:
                try:
                    children.append([name.decode(), total, count, folders])
                except UnicodeDecodeError:
                    continue
            record = [path, size, files, dirs, children]
            yield (
                path,
                dirs,
                more,
                json.dumps(record, ensure_ascii=False, separators=(",", ":")).encode()
                + b"\n",
            )
            more = True
            if len(batch) < 1024:
                break
        stack.append(descendants(ident, path + "/" if path else ""))


def write_pages(db, folder, journal, previous_pages):
    import gzip

    starts = {p[0] for p in previous_pages}
    pages = []

    def flush(group):
        if not group:
            return
        raw = b"".join(row for _, row in group)
        data = gzip.compress(raw, compresslevel=3, mtime=0)
        if len(data) > WIRE_LIMIT:
            if len(group) == 1:
                raise ValueError("Index row too large")
            mid = len(group) // 2
            flush(group[:mid])
            flush(group[mid:])
            return
        digest = hashlib.sha256(data).hexdigest()
        name = page_name(digest)
        out = folder / name
        journal.execute("insert or ignore into pages values(?)", (name,))
        journal.commit()
        if (
            not out.exists()
            or out.stat().st_size != len(data)
            or out.read_bytes() != data
        ):
            with (folder / TEMP).open("xb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.replace(folder / TEMP, out)
        pages.append([group[0][0], group[-1][0], digest, len(data), len(raw)])

    group = []
    length = 0
    for path, dirs, more, line in subtree_rows(db):
        # Keep small subtrees together and retain existing boundaries on updates.
        if group and (
            length + len(line) > PAGE_TARGET
            or (
                not more
                and (
                    path in starts
                    or (length > PAGE_TARGET // 2 and dirs * 64 > PAGE_TARGET - length)
                )
            )
        ):
            flush(group)
            group = []
            length = 0
        group.append((path, line))
        length += len(line)
    flush(group)
    return pages


def publish(root, mode, workers, minutes=60):
    if (
        mode not in ("full", "refresh", "discard")
        or not 1 <= workers <= 256
        or not 1 <= minutes <= 10080
    ):
        raise ValueError("Bad options")
    if not root.is_absolute() or root.resolve() != root or not root.is_dir():
        raise ValueError("Bad root")
    folder = root / INDEX
    if mode == "discard" and not folder.exists():
        return
    oldmask = os.umask(0o077)
    folder.mkdir(mode=0o700, exist_ok=True)
    fd = os.open(folder, os.O_DIRECTORY | os.O_NOFOLLOW)
    with contextlib.ExitStack() as cleanup:
        cleanup.callback(os.umask, oldmask)
        cleanup.callback(os.close, fd)
        s = os.fstat(fd)
        if s.st_uid != os.geteuid() or s.st_mode & 0o077:
            raise ValueError("Index directory must be private")
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        prev = previous(folder, replacing=mode == "full")
        old = folder / prev["database"] if prev else None
        checkpoint = folder / PROGRESS
        stage = folder / STAGE
        temp = folder / TEMP
        scratch = (checkpoint, folder / (PROGRESS + "-journal"), stage, temp)
        allowed = {SUMMARY, old.name} if old else set()
        previous_pages = prev["pages"] if prev and "retire" not in prev else []
        previous_names = {page_name(p[2]) for p in previous_pages}
        if prev and "retire" in prev:
            previous_names.update(prev["retire"])
        allowed.update(previous_names)
        obsolete = set()
        for f in folder.iterdir():
            info = f.lstat()
            if (
                not stat.S_ISREG(info.st_mode)
                or info.st_uid != os.geteuid()
                or info.st_nlink != 1
            ):
                raise ValueError("Unsafe index file")
        # Recover an interruption on either side of the atomic manifest swap.
        retired = None
        committed = False
        if checkpoint.exists():
            with contextlib.closing(sqlite3.connect(checkpoint)) as db:
                db.execute("pragma trusted_schema=off")
                if db.execute(
                    "select 1 from sqlite_master where type='table' and name='pages'"
                ).fetchone():
                    for (name,) in db.execute("select name from pages"):
                        if not PART.fullmatch(name):
                            raise ValueError("Unexpected partition")
                        allowed.add(name)
                        if name not in previous_names:
                            obsolete.add(name)
                if db.execute(
                    "select 1 from sqlite_master where type='table' and name='publication'"
                ).fetchone():
                    swap = db.execute(
                        "select previous,upcoming from publication"
                    ).fetchone()
                    if swap:
                        before, after = swap
                        current = old.name if old else None
                        if current not in (before, after):
                            raise ValueError("Unexpected generation")
                        committed = current == after
                        retired = before if committed else after
                        if retired and retired != current and NAMES.fullmatch(retired):
                            allowed.add(retired)
                        elif retired:
                            raise ValueError("Invalid generation")
        if any(f not in scratch and f.name not in allowed for f in folder.iterdir()):
            raise ValueError("Unexpected files in index")
        for name in obsolete:
            (folder / name).unlink(missing_ok=True)
        if retired:
            (folder / retired).unlink(missing_ok=True)
        if committed:
            checkpoint.unlink()
        stage.unlink(missing_ok=True)
        temp.unlink(missing_ok=True)
        if mode == "discard":
            for f in scratch:
                f.unlink(missing_ok=True)
            return
        start = now_ms()
        if (
            mode == "refresh"
            and prev
            and not checkpoint.exists()
            and 0 <= start - prev["at"] <= minutes * 60000
        ):
            return
        out = folder / ("folders-" + uuid.uuid4().hex + ".sqlite")
        published = False
        try:
            with contextlib.closing(
                sqlite3.connect(checkpoint, check_same_thread=False)
            ) as db:
                progress = Checkpoint(db, root, minutes, mode == "full")
                try:
                    size, count, dirs, reused = build(root, progress, stage, workers)
                finally:
                    db.commit()
                db.execute("create table if not exists pages(name text primary key)")
                db.execute("delete from pages")
                db.executemany(
                    "insert into pages values(?)", [(n,) for n in previous_names]
                )
                db.execute("delete from publication")
                db.execute(
                    "insert into publication values(?,?)",
                    (old.name if old else None, out.name),
                )
                db.commit()
            os.replace(stage, out)
            with out.open("rb") as f:
                os.fsync(f.fileno())
            with contextlib.closing(readonly(out)) as db:
                rows = children(db, 1)
                with contextlib.closing(sqlite3.connect(checkpoint)) as journal:
                    journal.execute("pragma trusted_schema=off")
                    pages = write_pages(db, folder, journal, previous_pages)
            page_names = {page_name(p[2]) for p in pages}
            content_size = out.stat().st_size + sum(
                (folder / name).stat().st_size for name in page_names
            )
            data = dict(
                format=FORMAT,
                database=out.name,
                pages=pages,
                pageVersion=1,
                started=start,
                at=int(time.time() * 1000),
                reused=reused,
                files=count + 2 + len(page_names),
                folders=dirs + 1,
                children=rows,
            )
            # Iterating to a stable length avoids a circular dependency on summary size.
            payload = b""
            for _ in range(6):
                overhead = content_size + len(payload)
                data.update(indexBytes=overhead, bytes=size + overhead)
                new = json.dumps(
                    data, ensure_ascii=False, separators=(",", ":")
                ).encode()
                if len(new) == len(payload):
                    payload = new
                    break
                payload = new
            if overhead != content_size + len(payload) or len(payload) > 4194304:
                raise ValueError("Summary size")
            with temp.open("xb") as f:
                f.write(payload)
                f.flush()
                os.fsync(f.fileno())
            os.replace(temp, folder / SUMMARY)
            published = True
            for name in previous_names - page_names:
                (folder / name).unlink(missing_ok=True)
            if old:
                old.unlink(missing_ok=True)
            checkpoint.unlink(missing_ok=True)
            report(
                done=True,
                bytes=data["bytes"],
                files=count + 2 + len(page_names),
                folders=dirs + 1,
                reused=reused,
                indexBytes=overhead,
                seconds=(data["at"] - start) / 1000,
            )
        finally:
            stage.unlink(missing_ok=True)
            if not published:
                # The signal can arrive between os.replace and the Python assignment.
                active = previous(folder, replacing=mode == "full")
                if not active or active["database"] != out.name:
                    out.unlink(missing_ok=True)
                temp.unlink(missing_ok=True)


def query(root, relative):
    """Read an indexed subtree, without listing the live filesystem."""
    directory = root / INDEX
    if directory.is_symlink() or root.resolve() != root:
        raise ValueError("Unsafe path")
    data = previous(directory)
    if not data:
        raise FileNotFoundError()
    if not relative:
        return data
    if relative == INDEX:
        return dict(
            data,
            bytes=data["indexBytes"],
            files=2 + len(data["pages"]),
            folders=1,
            children=[],
        )
    with contextlib.closing(readonly(directory / data["database"])) as db:
        ident = 1
        ancestors = [[data["bytes"], data["files"], data["folders"]]]
        for part in relative.split("/"):
            name = part.encode()
            if not valid_name(name):
                raise ValueError("Invalid folder")
            result = db.execute(
                "select id,total,count,folders from folders where parent=? and name=?",
                (ident, name),
            ).fetchone()
            if not result:
                raise FileNotFoundError()
            ident, size, files, dirs = result
            ancestors.append([size, files, dirs])
        return dict(
            data,
            bytes=size,
            files=files,
            folders=dirs,
            children=children(db, ident),
            ancestors=ancestors[:-1],
        )


def run_request(request):
    import base64
    import signal

    def shutdown(*_):
        raise KeyboardInterrupt()

    signal.signal(signal.SIGTERM, shutdown)
    signal.signal(signal.SIGHUP, shutdown)
    try:
        root = Path(request["mount"])
        if not root.is_absolute() or root.resolve() != root or root == Path("/"):
            raise ValueError("Invalid mount")
        mounts = {
            line.split()[4]: line.split()[5].split(",")
            for line in Path("/proc/self/mountinfo").read_text().splitlines()
        }
        encoded = (
            str(root)
            .replace("\\", "\\134")
            .replace(" ", "\\040")
            .replace("\t", "\\011")
            .replace("\n", "\\012")
        )
        if encoded not in mounts or any(p.startswith(encoded + "/") for p in mounts):
            report(error="Select an exact drive mount without nested mounts.")
            return
        if request["mode"] != "read":
            if "rw" not in mounts[encoded] or os.statvfs(root).f_flag & os.ST_RDONLY:
                report(error="The drive is mounted read-only. Retry on this device.")
                return
            os.nice(10)
            publish(root, request["mode"], request["workers"], request["minutes"])
            if request["mode"] == "discard":
                report(discarded=True)
                return
        data = query(root, request["relative"])
        encoded = base64.b64encode(
            json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode()
        ).decode()
        for start in range(0, len(encoded), 800):
            report(chunk=encoded[start : start + 800])
        report(complete=True)
    except IncompatibleIndex:
        report(
            error="Incompatible drive index. Select Full rescan on a writable job to replace it."
        )
    except BlockingIOError:
        report(error="Another indexer is already running.")
    except PermissionError:
        report(error="Access denied. Check the drive mount and permissions.")
    except FileNotFoundError:
        report(error="A folder or the index is missing. Refresh the drive and retry.")
    except KeyboardInterrupt:
        report(error="Indexing paused. Refresh to resume saved progress.")
    except (ValueError, OSError, sqlite3.Error, KeyError, TypeError):
        report(
            error="Index unavailable. Check storage space, ownership and the drive mount."
        )
''';
