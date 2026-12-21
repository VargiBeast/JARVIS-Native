"""Run the shipping schema and import lookup on disposable SQLite fixtures."""
import pathlib
import re
import sqlite3
import statistics
import tempfile
import time
import platform

root = pathlib.Path(__file__).resolve().parents[1]
source = (root / "Sources/JARVISServices/SQLiteMemoryStore.swift").read_text()


def sql_after(anchor):
    return source.split(anchor, 1)[1].split('"""', 2)[1]


v1 = sql_after("private var schemaV1:")
v2 = sql_after("private var schemaV2:")
lookup = sql_after("let lookup = try prepare(")
thread_query = sql_after("let conversationSQL =")
message_query = sql_after("let messageSQL =")
save = sql_after("public func saveMessage(")


def add(db, i, thread, position):
    db.execute(save, (str(i), thread, "assistant", "bluebird", "complete", None,
                      position, "2026-01-01", 0.5, 0.2, 18, 0.1, None))


def fixture():
    with tempfile.TemporaryDirectory() as directory:
        path = pathlib.Path(directory) / "fixture.sqlite"
        db = sqlite3.connect(path)
        db.executescript(v1)
        db.execute("INSERT INTO conversations VALUES ('abc','Example',0,'a','b')")
        add(db, 0, "abc", 0)
        db.commit()
        db.executescript(v2)
        db.execute("INSERT INTO legacy_threads VALUES ('db','one','abc')")
        db.execute("INSERT INTO conversation_fts VALUES ('bluebird','abc','0')")
        db.commit()
        db.close()
        db = sqlite3.connect(path)
        db.execute("PRAGMA foreign_keys=ON")
        assert db.execute(lookup, ("db", "one")).fetchone() == ("abc", 1)
        assert db.execute(message_query).fetchone()[7:11] == (0.5, 0.2, 18, 0.1)
        assert db.execute("SELECT count(*) FROM conversation_fts WHERE conversation_fts MATCH 'bluebird'").fetchone()[0] == 1
        db.execute("SAVEPOINT jarvis_write")
        add(db, 1, "abc", 1)
        db.execute("ROLLBACK TO jarvis_write")
        db.execute("RELEASE jarvis_write")
        assert db.execute("SELECT count(*) FROM messages").fetchone()[0] == 1
        db.execute("DELETE FROM conversation_fts WHERE conversation_id='abc'")
        db.execute("DELETE FROM conversations WHERE id='abc'")
        for table in ["conversation_fts", "messages", "legacy_threads"]:
            assert db.execute("SELECT count(*) FROM " + table).fetchone()[0] == 0
        assert db.execute("PRAGMA quick_check").fetchone() == ("ok",)
        db.close()
    print("PASS schema upgrade, reopen, timing columns, FTS, rollback, cascade, integrity")


def trial(cached):
    db = sqlite3.connect(":memory:")
    db.executescript(v1 + v2)
    for i in range(20):
        db.execute("INSERT INTO conversations VALUES (?, 'Example', 0, 'a', 'b')", (str(i),))
        db.execute("INSERT INTO legacy_threads VALUES ('db', ?, ?)", (str(i), str(i)))
    positions = {}
    start = time.perf_counter()
    for i in range(500):
        thread = str(i % 20)
        if cached:
            if thread not in positions:
                positions[thread] = db.execute(lookup, ("db", thread)).fetchone()[1]
            position = positions[thread]
            positions[thread] += 1
        else:
            list(db.execute(thread_query))
            position = sum(row[1] == thread for row in db.execute(message_query))
        add(db, i, thread, position)
    duration = (time.perf_counter() - start) * 1000
    assert db.execute("SELECT count(*) FROM messages WHERE position=24").fetchone()[0] == 20
    db.close()
    return duration


if __name__ == "__main__":
    print(platform.system(), platform.machine(), platform.python_version(), sqlite3.sqlite_version)
    fixture()
    for cached in (False, True):
        values = [trial(cached) for _ in range(5)]
        print("cached" if cached else "full reads", "median ms", round(statistics.median(values), 2),
              "trials", [round(value, 2) for value in values])
