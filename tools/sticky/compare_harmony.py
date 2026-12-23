"""Compare A' in the duet loop and its three harmonic studies."""
import wave
import sys
import array
from pathlib import Path

def bar(n):
    return 48000 * 240 * n // 104

def read(name):
    with wave.open(str(Path('build') / f'sticky-{name}.wav')) as f:
        assert f.getparams()[:3] == (1,2,48000)
        return array.array('h', f.readframes(f.getnframes()))

base = read('duet-loop')
orders = 'orders' in sys.argv[1:]
names = ('h1','h3','h4','h5') if orders else ('duet-loop','h1','h2','h3')
filename = 'sticky-harmony-orders.wav' if orders else 'sticky-harmony-comparison.wav'
if 'phrases' in sys.argv[1:]:
    base = read('h4')
    names = ('h4','h4-p1','h4-p2','h4-p3')
    filename = 'sticky-h4-phrases.wav'
if 'battle' in sys.argv[1:]:
    base = read('h4-p2')
    names = ('h4-p2','h4-p4')
    filename = 'sticky-p2-vs-p4.wav'
with wave.open(str(Path('build') / filename),'wb') as out:
    out.setparams((1,2,48000,0,'NONE',''))
    for name in names:
        x = read(name)
        if name in ('h4','h5'):
            first, second = ('h1','h3') if name == 'h4' else ('h3','h1')
            assert x == read(first)[:bar(8)] + read(second)[bar(8):]
        assert x[:bar(7)] == base[:bar(7)] and x[bar(9):] == base[bar(9):]
        clip = x[bar(6):bar(10)+24000]
        for j in range(1800):
            clip[-1-j] = int(clip[-1-j]*j/1800)
        out.writeframes(clip.tobytes()+bytes(2*(480000-len(clip))))
