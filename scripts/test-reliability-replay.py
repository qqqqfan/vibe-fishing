#!/usr/bin/env python3
"""Offline, same fixtures and expectations for both builds. No GUI or account access."""
import pathlib, subprocess, tempfile
root = pathlib.Path(__file__).resolve().parents[1]
ref = 'v0.9.78'
run = lambda args: subprocess.run(args, cwd=root, check=True)
with tempfile.TemporaryDirectory() as t:
    tmp = pathlib.Path(t)
    paths = subprocess.check_output(['git','ls-tree','-r','--name-only',ref,'Sources/RelayCore'],cwd=root,text=True).splitlines()
    baseline = []
    for rel in paths:
        if not rel.endswith('.swift'): continue
        f = tmp / pathlib.Path(rel).name
        f.write_bytes(subprocess.check_output(['git','show',ref+':'+rel],cwd=root)); baseline.append(f)
    for label, files, flags in [('baseline',baseline,[]),('candidate',sorted((root/'Sources/RelayCore').glob('*.swift')),['-D','HARDENED'])]:
        print('\n'+label,flush=True)
        out = tmp / label
        run(['xcrun','swiftc','-swift-version','5','-parse-as-library',*flags,*map(str,files),'Tests/ReliabilityReplay.swift','-o',str(out)])
        run([str(out)]+(['--strict'] if label=='candidate' else []))
