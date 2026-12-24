"""Audition B2c on pass five of the established six-pass recording."""
from pathlib import Path
import wave

def load(name):
    with wave.open(str(Path('build')/f'fireflies-{name}.wav')) as f:
        assert f.getparams()[:3] == (1, 2, 48000)
        return f.readframes(f.getnframes())

old = load('woods-six')
b, c = load('c5b-l4'), load('c5c-l4')
size = len(b)
assert len(old) == 6*size
takes = [old[i*size:(i+1)*size] for i in range(6)]
takes[4] = load('b2c')
cut = 34*96000
for i, (journey, summit) in enumerate(zip(
        ('c5b-l4','b2','b3','c5b-l4','b2c','b3'), (b,c)*3)):
    assert takes[i] == load(journey)[:cut] + summit[cut:]
    assert takes[i][:96000] == b[:96000] and takes[i][-96000:] == b[-96000:]
    print(journey, [round(i*size/96000 + bar*120/66,2) for bar in (0,12,20)])

name = 'finding-home-six'
audio = b''.join(takes)
out = Path('build')/f'fireflies-{name}.wav'
if not out.exists():
    with wave.open(str(out),'wb') as f:
        f.setparams((1,2,48000,0,'NONE',''))
        f.writeframes(audio)
assert load(name)==audio
print(len(audio)/96000)
