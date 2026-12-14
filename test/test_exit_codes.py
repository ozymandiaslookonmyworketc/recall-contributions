"""The pipeline's exit codes are one table: process.sh's EXIT_* names, refile.py's and deliver.py's
EXIT_* constants, and the app's PipelineExit (Sources/CallRecorder/PipelineExit.swift) agree."""
import os
import re

import pytest

from conftest import PIPELINE

ROOT = os.path.dirname(PIPELINE)
SWIFT = os.path.join(ROOT, "Sources", "CallRecorder", "PipelineExit.swift")


def shell_codes():
    text = open(os.path.join(PIPELINE, "process.sh")).read()
    return {m.group(1): int(m.group(2)) for m in re.finditer(r"^readonly EXIT_([A-Z_]+)=(\d+)\b", text, re.M)}


def refile_codes():
    import deliver
    import refile
    out = {k[len("EXIT_"):]: v for k, v in vars(refile).items() if k.startswith("EXIT_") and isinstance(v, int)}
    out["DELIVERY_FAILED"] = deliver.EXIT_FAILED
    return out


def key(name):
    """NO_CLI, noCLI and noCli are one name."""
    return name.replace("_", "").lower()


def test_process_sh_exits_only_by_name():
    codes = shell_codes()
    assert codes["FILED"] == 0 and len(set(codes.values())) == len(codes)
    text = open(os.path.join(PIPELINE, "process.sh")).read()
    body = re.sub(r"(^|\s)#.*", "", text[text.rindex("readonly EXIT_"):])   # not in comments
    # A bare number is only the signal exit of the trap (128 + 15).
    assert set(re.findall(r"(?<![\w'])exit (\d+)", body)) <= {"143"}
    assert set(re.findall(r'exit "\$EXIT_([A-Z_]+)"', body)) == set(codes)   # each one used, none made up


def test_refile_and_deliver_agree_with_process_sh():
    sh, r = shell_codes(), refile_codes()
    # refile.py's own name for a failed try: Notion couldn't be changed.
    assert r.pop("NOTION") == sh["FAILED"]
    for name, n in r.items():
        if name in sh:
            assert sh[name] == n, name
        else:
            assert n not in sh.values(), f"refile.py's {name} reuses a process.sh number"


def test_the_app_has_the_same_table():
    if not os.path.exists(SWIFT):
        pytest.skip("PipelineExit.swift isn't there yet")
    swift = {key(m.group(1)): int(m.group(2))
             for m in re.finditer(r"^\s*case\s+(\w+)\s*=\s*(\d+)", open(SWIFT).read(), re.M)}
    want = {key(k): v for k, v in shell_codes().items()}
    want.update({key(k): v for k, v in refile_codes().items() if k != "NOTION"})
    for name, n in want.items():
        assert swift.get(name) == n, f"PipelineExit.{name}: {swift.get(name)} in Swift, {n} in the pipeline"
    assert set(swift) == set(want), f"only in Swift: {sorted(set(swift) - set(want))}"


def test_a_gone_call_folder_has_its_own_code():
    """The app drops a call whose folder is gone (24) instead of retrying it as busy (15) forever."""
    sh = shell_codes()
    others = {v for k, v in sh.items() if k != "GONE"} | set(refile_codes().values())
    assert sh["GONE"] not in others
