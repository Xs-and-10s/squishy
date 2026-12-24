"""Render the six-loop rotation: python3 tools/fireflies/six_loops.py [odin]

Run from the project root. Writes build/fireflies-v4-1.wav to -6.wav and
build/fireflies-v4-six.wav.
"""
import array, subprocess, sys, wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

BUILD = Path('build')
# Peak, bells, trees. No two loops share both their bells and their trees.
# Loop 5 is B2c: B2's trees, but bar 16 goes back to the original (B0).
LOOPS = [
    ('c5b', 'l4', 'b0'),
    ('c5c', 'm1', 'b2'),
    ('c5b', 'm2', 'b3'),
    ('c5c', 'm3', 'b1'),
    ('c5b', 'm2', 'b2'),
    ('c5c', 'm1', 'b3'),
]
OPTIONS = 'low,clear,spark,shallow'
FADE = 1440


def bar(n):
    return 48000*120*n//66


def read(path):
    with wave.open(str(path)) as w:
        assert w.getparams()[:3] == (1, 2, 48000)
        return array.array('h', w.readframes(w.getnframes()))


def save(path, x):
    with wave.open(str(path), 'wb') as w:
        w.setparams((1, 2, 48000, 0, 'NONE', ''))
        w.writeframes(x.tobytes())


def render(exe, name, peak, bells, trees):
    path = BUILD/f'fireflies-{name}.wav'
    subprocess.run([str(exe.resolve()), str(path), 't4', 'r4', peak, bells, trees, 'build', OPTIONS],
                   check=True, stdout=subprocess.DEVNULL)
    return read(path)


def main():
    odin = sys.argv[1] if len(sys.argv) > 1 else 'odin'
    BUILD.mkdir(exist_ok=True)
    exe = BUILD/'fireflies-v4'
    subprocess.run([odin, 'build', 'tools/fireflies', '-o:speed', f'-out:{exe}'], check=True)
    jobs = [(f'v4-{i}', *loop) for i, loop in enumerate(LOOPS, 1)]
    jobs.append(('v4-home', 'c5b', 'm2', 'b0'))
    with ThreadPoolExecutor(4) as pool:
        *takes, home = pool.map(lambda job: render(exe, *job), jobs)

    five, cut = takes[4], bar(15)
    for j in range(cut-FADE, cut):
        t = (j-cut+FADE)/FADE
        five[j] = round(five[j]+t*t*(3-2*t)*(home[j]-five[j]))
    five[cut:] = home[cut:]
    save(BUILD/'fireflies-v4-5.wav', five)

    # Any loop can follow any other: the last and first eighths of a second match.
    for x in takes:
        assert len(x) == bar(36)
        assert x[:6000] == takes[0][:6000] and x[-6000:] == takes[0][-6000:]
    six = array.array('h')
    for x in takes:
        six.extend(x)
    save(BUILD/'fireflies-v4-six.wav', six)


main()
