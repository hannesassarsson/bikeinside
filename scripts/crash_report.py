#!/usr/bin/env python3
"""Prints where the app crashed, from the newest macOS crash report (.ips).

    python3 crash_report.py <app binary> [folder to copy the report to]
"""
import glob, json, os, shutil, subprocess, sys, time

binary = sys.argv[1]
for _ in range(20):  # the system writes the report a few seconds after the crash
    found = [f for d in ('~/Library/Logs/DiagnosticReports', '/Library/Logs/DiagnosticReports')
             for f in glob.glob(os.path.expanduser(d) + '/Pedly*.ips') if time.time() - os.path.getmtime(f) < 120]
    if found: break
    time.sleep(1)
else:
    sys.exit('no crash report found')
path = max(found, key=os.path.getmtime)
if len(sys.argv) > 2: shutil.copy(path, sys.argv[2])
report = json.loads(open(path).read().split('\n', 1)[1])
images = report['usedImages']
print('CRASH', json.dumps(report.get('exception')), json.dumps(report.get('termination')), json.dumps(report.get('asi')))
dsym = binary.split('/Contents/')[0] + '.dSYM/Contents/Resources/DWARF/' + os.path.basename(binary)
for thread in report['threads']:
    if not thread.get('triggered'): continue
    print('thread', thread.get('name') or thread.get('queue') or '')
    for f in thread['frames'][:45]:
        image = images[f['imageIndex']]; symbol = f.get('symbol', '')
        if image.get('name') == os.path.basename(binary):
            base = image['base']
            out = subprocess.run(['atos', '-o', dsym if os.path.exists(dsym) else binary, '-arch', image.get('arch', 'arm64'), '-l', hex(base), hex(base + f['imageOffset'])],
                                 capture_output=True, text=True).stdout.strip()
            symbol = out or symbol
        print('  ', image.get('name', '?'), symbol or hex(f['imageOffset']))
