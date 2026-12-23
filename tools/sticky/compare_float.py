"""Compare the Slow Float transitions. Pass t4 for T1, T2 and T4."""
import sys
from pathlib import Path
import array
import wave

folder = Path('build')
hybrid = 't4' in sys.argv[1:]
reel = 'sticky-t1-t2-t4.wav' if hybrid else 'sticky-b-to-c.wav'
names = ('ripple', 'suspense', 'undertone') if hybrid else ('float', 'ripple', 'suspense', 'skip')
if 't5' in sys.argv[1:]:
    reel, names = 'sticky-t2-t4-t5.wav', ('suspense', 'undertone', 'linger')
with wave.open(str(folder/reel), 'wb') as out:
    rate = 48000
    out.setparams((1, 2, rate, 0, 'NONE', ''))
    for name in names:
        with wave.open(str(folder/f'sticky-{name}.wav'), 'rb') as w:
            assert w.getparams()[:3] == (1, 2, rate)
            w.setpos(12*240*rate//104)
            clip = array.array('h', w.readframes(3*240*rate//104))
        for i in range(2400):
            clip[-1-i] = int(clip[-1-i]*i/2400)
        out.writeframes(clip.tobytes()+bytes(2*(8*rate-len(clip))))
