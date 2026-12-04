"""Doubao turn hooks. No network, UI automation, prompt logging or playback toggles."""
import fcntl
import hashlib
import json
import os
import stat
import sys
import tempfile
import time
import uuid
from pathlib import Path


def key(value):
    if isinstance(value, str) and 0 < len(value.encode()) <= 512:
        return hashlib.sha256(value.encode()).hexdigest()
    return None


def directory(path, create=False):
    if create:
        path.mkdir(mode=0o700, exist_ok=True)
    s = path.lstat()
    if not stat.S_ISDIR(s.st_mode) or s.st_uid != os.getuid():
        raise ValueError('invalid directory')
    return path


def save(path, obj):
    fd, tmp = tempfile.mkstemp(prefix='.vf-tmp-', dir=path.parent)
    try:
        with os.fdopen(fd, 'w') as f:
            json.dump(obj, f, separators=(',', ':'))
        os.replace(tmp, path)
    finally:
        try: os.unlink(tmp)
        except FileNotFoundError: pass


def main():
    phase = {'UserPromptSubmit': 'running', 'Stop': 'completed'}
    if len(sys.argv) != 2 or sys.argv[1] not in phase: return
    name = sys.argv[1]
    payload = sys.stdin.buffer.read(1048577)
    if len(payload) > 1048576: return
    data = json.loads(payload)
    if not isinstance(data, dict) or data.get('hook_event_name') != name: return
    if data.get('agent_type') not in (None, '', 'main_agent'): return
    session, turn = key(data.get('session_id')), key(data.get('turn_id'))
    if not session or (data.get('turn_id') not in (None, '') and not turn): return
    del data, payload
    base = os.getenv('PLUGIN_DATA')
    inbox = Path(os.environ.get('MOYU_RELAY_INBOX', Path.home() / 'Library/Application Support/MoyuRelay/inbox'))
    private = None
    if base and Path(base).is_absolute():
        try:
            private = directory(directory(Path(base)) / 'VibeFishingEvents', create=True)
        except (OSError, ValueError): pass
    if private is None:
        # Only use the pre-existing receiver inbox, never create an arbitrary host folder.
        directory(inbox)
    root = private if private is not None else inbox
    ledger = directory(root / '.vf-turns', create=True)
    # Keep the handler bounded and do not block the host's lifecycle on failures.
    fd = os.open(ledger / (session + '.lock'), os.O_NOFOLLOW | os.O_CREAT | os.O_RDWR, 0o600)
    with os.fdopen(fd, 'r+') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        meta = ledger / (session + '.json')
        try:
            with os.fdopen(os.open(meta, os.O_NOFOLLOW | os.O_RDONLY)) as f: old = json.load(f)
        except FileNotFoundError: old = {}
        if name == 'UserPromptSubmit':
            if not turn: turn = old.get('turn') if old.get('active') else None
            turn = turn or str(uuid.uuid4())
            if old.get('turn') == turn: return
        else:
            if not old.get('active') or (turn and turn != old['turn']): return
            turn = old['turn']
        eid = str(uuid.uuid4()); ts = time.time()
        event = dict(id=eid, source='doubao', session_id=session, turn_id=turn, state=phase[name], timestamp=ts)
        save(root / ('vf-'+eid+'.json'), event)
        save(meta, dict(turn=turn, active=name=='UserPromptSubmit'))
        if private is not None:
            try:
                directory(inbox)
                save(inbox / ('vf-'+eid+'.json'), event)
            except (OSError, ValueError): pass
            # A disconnected reader does not cause indefinite growth of the event queue.
            events = sorted(private.glob('vf-*.json'), key=lambda f:f.stat().st_mtime, reverse=True)
            for p in events[128:]: p.unlink(missing_ok=True)

if __name__ == '__main__':
    try: main()
    except (OSError, ValueError, TypeError, KeyError, RecursionError): pass
