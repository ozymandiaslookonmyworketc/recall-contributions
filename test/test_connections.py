"""connections.py: only the LinkedIn connections that match a call's attendees reach a session."""
import json

EXPORT = """Notes:
"When exporting your connection data, you may notice that some of the email addresses are missing."

First Name,Last Name,URL,Email Address,Company,Position,Connected On
Dana,Cohen,https://www.linkedin.com/in/dana-cohen-example,dana@acme-corp.com,Acme,"VP Sales, EMEA",12 Mar 2024
José,Núñez,https://www.linkedin.com/in/jose-example,,Globex,CTO,01 Jan 2023
Sam,Lee,https://www.linkedin.com/in/sam-example,sam@other.example,Initech,Engineer,05 May 2022
"""


def test_matches_by_full_name_or_email_without_emails(tmp_path):
    import connections
    p = tmp_path / "Connections.csv"
    p.write_text(EXPORT)
    got = connections.matches(str(p), [{"name": "dana cohen"}, {"name": "Jose Nunez"}, {"name": "Lee"}, {"name": "X Y", "email": "SAM@other.example"}])
    assert [r["Last Name"] for r in got] == ["Cohen", "Núñez", "Lee"]
    assert got[0]["Position"] == "VP Sales, EMEA" and all("Email Address" not in r for r in got)
    assert connections.matches(str(p), [{"name": "Lee"}]) == []   # a surname alone matches nobody


def test_written_when_the_analysis_session_reads_it(tmp_path):
    """Round 8: from the people the app knows were on the call (meta.json), never call.json."""
    from conftest import run_py
    p = tmp_path / "Connections.csv"
    p.write_text(EXPORT)
    d = tmp_path / "call"
    d.mkdir()
    (d / "meta.json").write_text(json.dumps({"invitees": [{"name": "Dana Cohen", "email": ""}],
                                             "contact": {"name": "Nobody Here", "emails": ["sam@other.example"]}}))
    (d / "call.json").write_text(json.dumps({"attendees": [{"name": "Jose Nunez", "email": ""}]}))
    ev = json.dumps({"tool_name": "Read", "tool_input": {"file_path": str(d / "linkedin-matches.json")}})
    env = {"CALLREC_CALL_DIR": str(d), "CALLREC_CONNECTIONS": str(p)}
    run_py("session_wait.py", stdin=ev, env={**env, "CALLREC_ROLE": "filing"})
    assert not (d / "linkedin-matches.json").exists()   # only for the analysis session
    run_py("session_wait.py", stdin=json.dumps({"tool_name": "Read", "tool_input": {"file_path": str(d / "call.json")}}),
           env={**env, "CALLREC_ROLE": "analysis"})
    assert not (d / "linkedin-matches.json").exists()   # only when it reads the matches themselves
    run_py("session_wait.py", stdin=ev, env={**env, "CALLREC_ROLE": "analysis"})
    m = json.loads((d / "linkedin-matches.json").read_text())["matches"]
    assert [r["URL"] for r in m] == ["https://www.linkedin.com/in/dana-cohen-example", "https://www.linkedin.com/in/sam-example"]
