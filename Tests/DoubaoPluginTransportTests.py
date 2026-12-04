"""Exercise the actual packaged plugin commands, not a mock of their side effects."""
import json, os, subprocess, sys, tempfile
from pathlib import Path
from zipfile import ZipFile


def run(archive):
    with tempfile.TemporaryDirectory(prefix='vf transport ') as tmp:
        p = Path(tmp); root = p/'plugin with space'; data = p/'data'; data.mkdir(mode=0o700)
        inbox = p/'inbox'; inbox.mkdir(mode=0o700)
        with ZipFile(archive) as z: z.extractall(root)
        config = json.loads((root/'com.doubao/hooks/hooks.json').read_text())['hooks']
        assert set(config) == {'UserPromptSubmit', 'Stop'}
        assert config['UserPromptSubmit'][0]['hooks'][0].get('async') is False
        assert config['Stop'][0]['hooks'][0].get('async') is True
        env = {**os.environ, 'PLUGIN_ROOT': str(root), 'PLUGIN_DATA': str(data), 'MOYU_RELAY_INBOX': str(inbox)}
        def hook(name, session='sample', turn=None, **other):
            payload = {'session_id': session, 'hook_event_name': name, 'prompt': 'PRIVATE_FIXTURE', **other}
            if turn is not None: payload['turn_id'] = turn
            cmd = config[name][0]['hooks'][0]['command']
            r = subprocess.run(['/bin/sh','-c',cmd], input=json.dumps(payload), text=True, capture_output=True, env=env, check=True, timeout=3)
            assert r.stdout == r.stderr == ''
        def entries(path):
            return sorted((json.loads(f.read_text()) for f in path.glob('vf-*.json')),key=lambda x:x['timestamp'])
        queue = data/'VibeFishingEvents'
        hook('Stop'); hook('UserPromptSubmit', turn='a', agent_type='sub_agent'); assert not entries(inbox)
        hook('UserPromptSubmit', turn='a'); hook('UserPromptSubmit', turn='a'); hook('Stop',turn='b'); hook('Stop',turn='a'); hook('Stop',turn='a')
        events = entries(inbox); assert events == entries(queue)
        assert [e['state'] for e in events]==['running','completed'] and events[0]['turn_id']==events[1]['turn_id']
        assert all(e['source']=='doubao' and set(e)=={'source','id','turn_id','session_id','timestamp','state'} for e in events)
        # A missing/denied receiver path must not lose the documented private delivery.
        env['MOYU_RELAY_INBOX'] = str(p/'does-not-exist')
        hook('UserPromptSubmit', session='other'); hook('Stop',session='other')
        fallback=entries(queue)[-2:]; assert [e['state'] for e in fallback]==['running','completed']
        assert fallback[0]['turn_id']==fallback[1]['turn_id']; assert not (p/'does-not-exist').exists()
        for folder in [queue,inbox]:
            for f in folder.rglob('*'):
                if f.is_file(): assert b'PRIVATE_FIXTURE' not in f.read_bytes()
        # Feed the actual records into the compiled Swift action observer when supplied.
        if len(sys.argv)>2:
            subprocess.run([sys.argv[2]], input=json.dumps([events[0],events[0],events[1],events[1]]), text=True,check=True)
        print('PASS packaged start/stop, same turn, dual delivery IDs, duplicate/stale/child filtering, private-only fallback and no content on disk')

if __name__=='__main__': run(sys.argv[1])
