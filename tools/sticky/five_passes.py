"""Render the five-drum-pattern audition. Run python3 tools/sticky/five_passes.py."""
import subprocess
import wave
from pathlib import Path

folder = Path("build")
folder.mkdir(exist_ok=True)
renderer = folder / "sticky-five-preview"
subprocess.run(["odin","build","tools/sticky",f"-out:{renderer}"],check=True)

def read(path):
    with wave.open(str(path)) as f:
        assert f.getparams()[:3] == (1,2,48000)
        return f.readframes(f.getnframes())

def bar(n):
    return 2*(48000*240*n//104)

patterns = ("2223","3344","5535","2243","3425")
def arrangement(i):
    return ("p2","p4")[i%2], ("c1","c2","c3")[i%3], patterns[i%5]

assert len({arrangement(i) for i in range(30)}) == 30
passes = []
for i in range(5):
    p,c,pattern = arrangement(i)
    path = folder / f"sticky-pass-{i+1}-{pattern}.wav"
    subprocess.run([str(renderer),str(path),"float","linger","duet","h4",p,c,pattern],check=True)
    x = read(path)
    assert len(x)==bar(28)
    assert x[bar(13):]==read(folder/f"sticky-{p}-{c}.wav")[bar(13):]
    for take,start,end in zip(pattern,(0,2,6,10),(2,6,10,13)):
        ref = read(folder/f"sticky-r{take}.wav")
        if start==6 and p=="p4":
            assert x[bar(7):bar(9)] != ref[bar(7):bar(9)]
            assert x[bar(6):bar(7)]==ref[bar(6):bar(7)]
            assert x[bar(9):bar(10)]==ref[bar(9):bar(10)]
        else:
            assert x[bar(start):bar(end)]==ref[bar(start):bar(end)]
    passes.append(x)
    print(i+1,p,c,pattern,[round((i*len(x)+bar(j))/96000,2) for j in (0,2,6,10,14)])

out = folder / "sticky-five-passes.wav"
with wave.open(str(out),"wb") as f:
    f.setparams((1,2,48000,0,'NONE',''))
    for x in passes:
        f.writeframes(x)
assert read(out) == b''.join(passes)
