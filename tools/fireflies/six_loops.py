"""Render the six-loop rotation: python3 tools/fireflies/six_loops.py [odin]

Run from the project root. Writes build/fireflies-v5-<mix>-six.wav for each
of the mixes in MIXES (see remix.odin), and each loop on its own.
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
MIXES = {
    'full': ',full',
    'full-room': ',full,verb',
    'phone': ',phone',
    'phone-room': ',phone,verb',
}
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


def render(exe, name, mix, peak, bells, trees):
    path = BUILD/f'fireflies-{name}.wav'
    subprocess.run([str(exe.resolve()), str(path), 't4', 'r4', peak, bells, trees, 'build', OPTIONS+MIXES[mix]],
                   check=True, stdout=subprocess.DEVNULL)
    return read(path)


def main():
    odin = sys.argv[1] if len(sys.argv) > 1 else 'odin'
    BUILD.mkdir(exist_ok=True)
    exe = BUILD/'fireflies-v5'
    subprocess.run([odin, 'build', 'tools/fireflies', '-o:speed', f'-out:{exe}'], check=True)
    names = [*(str(i) for i in range(1, 7)), 'home']
    loops = [*LOOPS, ('c5b', 'm2', 'b0')]
    jobs = [(f'v5-{mix}-{name}', mix, *loop)
            for mix in MIXES for name, loop in zip(names, loops)]
    with ThreadPoolExecutor(4) as pool:
        takes = list(pool.map(lambda job: render(exe, *job), jobs))
    for i, mix in enumerate(MIXES):
        join(mix, *takes[7*i:7*i+7])


def join(mix, *takes):
    *takes, home = takes
    five, cut = takes[4], bar(15)
    for j in range(cut-FADE, cut):
        t = (j-cut+FADE)/FADE
        five[j] = round(five[j]+t*t*(3-2*t)*(home[j]-five[j]))
    five[cut:] = home[cut:]
    save(BUILD/f'fireflies-v5-{mix}-5.wav', five)

    # Any loop can follow any other: the last and first eighths of a second
    # match, give or take the end of the room's tail (0.03 % of full scale).
    for x in takes:
        assert len(x) == bar(36)
        for edge in (slice(0, 6000), slice(-6000, None)):
            assert all(abs(a-b) <= 10 for a, b in zip(x[edge], takes[0][edge]))
    six = array.array('h')
    for x in takes:
        six.extend(x)
    save(BUILD/f'fireflies-v5-{mix}-six.wav', six)


main()
