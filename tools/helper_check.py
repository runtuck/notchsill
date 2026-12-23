# Runs the player helper on its own, sends it commands and prints what it says: python3 tools/helper_check.py [next toggle ...]
import re, subprocess, sys, time
src = re.search(r'#"""\n(.*?)\n    """#', open('Source/NowPlaying.swift').read(), re.S).group(1)
p = subprocess.Popen(['/usr/bin/osascript', '-l', 'JavaScript', '-e', src], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
time.sleep(2)
for c in sys.argv[1:]:
    p.stdin.write((c.replace('_', ' ') + '\n').encode()); p.stdin.flush(); time.sleep(1.2)
print(subprocess.run(['ps', '-o', 'rss=,cputime=', '-p', str(p.pid)], capture_output=True, text=True).stdout.strip())
p.stdin.close(); t = time.time(); out = p.stdout.read().decode()
print('exit', p.wait(), 'after %.2fs' % (time.time() - t))
for l in out.splitlines(): print(l[:220], len(l))
