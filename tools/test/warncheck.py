"""warncheck.py BUILT.ahk OUT.ahk - copy of a build with "#Warn All, StdOut" on (validate it to list warnings)"""
import sys
s = open(sys.argv[1], encoding='utf-8').read()
first, rest = s.split('\n', 1)
open(sys.argv[2], 'w', encoding='utf-8', newline='\n').write(first + '\n#Warn All, StdOut\n' + rest)
