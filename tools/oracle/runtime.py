"""Shared execution for pinned PP harnesses. Importing this module runs nothing."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

if __package__:
    from . import upstream
else:
    import upstream


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def default_classpath():
    core = upstream.PLUGINS / upstream.PIN["jars"]["name.abuchen.portfolio"]["file"]
    others = sorted(path for path in upstream.PLUGINS.glob("*.jar")
                    if not path.name.startswith("name.abuchen.portfolio_"))
    return os.pathsep.join(map(str, [core, *others]))


def verify_runtime(classpath, *, core_override=None):
    """Verify the compiler and selected core, including explicit candidate pins."""
    upstream.verify(upstream.COMPILER, upstream.COMPILER_SHA)
    entries = {Path(item).resolve() for item in classpath.split(os.pathsep)}
    record = upstream.PIN["jars"]["name.abuchen.portfolio"]
    core, expected = core_override or (upstream.PLUGINS / record["file"], record["sha256"])
    core = Path(core)
    if core.resolve() not in entries:
        raise ValueError("The pinned PP core must be on the harness classpath")
    upstream.verify(core, expected)
    for record in upstream.PIN["jars"].values():
        jar = upstream.PLUGINS / record["file"]
        if jar.resolve() in entries and jar.resolve() != core.resolve():
            upstream.verify(jar, record["sha256"])


def compile_harness(sources, classes, *, classpath=None, core_override=None, **options):
    """Keep caller classpath order, fixture overrides and subprocess error handling."""
    cp = default_classpath() if classpath is None else classpath
    verify_runtime(cp, core_override=core_override)
    Path(classes).mkdir(parents=True, exist_ok=True)
    return subprocess.run(
        [str(upstream.JAVA), "-jar", str(upstream.COMPILER), "-21", "-cp", cp,
         "-d", str(classes), *(str(path) for path in sources)], **options)


def run_harness(source, arguments=(), *, main_class=None, extra_sources=()):
    """Compile in a fresh directory so an old fixture class cannot shadow a JAR."""
    source = Path(source)
    cp = default_classpath()
    scratch = upstream.ROOT / ".local/oracle"
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="harness-", dir=scratch) as classes:
        compile_harness([source, *extra_sources], classes, classpath=cp,
                        check=True, capture_output=True, text=True)
        raw = subprocess.check_output(
            [str(upstream.JAVA), "-cp", os.pathsep.join([classes, cp]),
             main_class or source.stem, *(str(value) for value in arguments)], text=True)
        return json.loads(raw)


def dumps(value, **options):
    """Add current runtime provenance without altering established result fields."""
    if isinstance(value, dict) and isinstance(value.get("provenance"), dict):
        value = {**value, "provenance": {**value["provenance"], "runtimeSha256": sha256(__file__)}}
    return json.dumps(value, **options)


REGISTERED = {
    "json-filter-edges": "JsonFilterEdgeOracle",
    "json-filter-provider": "JsonFilterProviderOracle",
    "json-filters": "JsonFilterOracle",
    "json-unicode": "JsonUnicodeOracle",
    "json-values": "JsonValueOracle",
    "variable-urls": "VariableURLOracle",
}


def run_registered(name, runner):
    source = Path(__file__).with_name(REGISTERED[name] + ".java")
    output = run_harness(source)
    output["provenance"] = {
        "engine": f"Portfolio Performance {upstream.VERSION}",
        "commit": upstream.COMMIT,
        "coreSha256": upstream.CORE_SHA,
        "compilerSha256": upstream.COMPILER_SHA,
        "sourceSha256": sha256(source),
        "runnerSha256": sha256(runner),
        "executedAtUTC": datetime.now(timezone.utc).isoformat(),
    }
    print(dumps(output, indent=2, ensure_ascii=False))
