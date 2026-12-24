"""Four bars either side of C, fifteen seconds per transition."""
from pathlib import Path
import array
import wave
import sys

def bar(n):
    return 48000*120*n//66

blend = 't4' in sys.argv[1:]
filename = 'fireflies-t0-t4-t3.wav' if blend else 'fireflies-b-to-c.wav'
with wave.open(str(Path('build')/filename),'wb') as out:
    out.setparams((1,2,48000,0,'NONE',''))
    for take in (('01','t4','t3') if blend else ('01','t1','t2','t3')):
        with wave.open(str(Path('build')/f'fireflies-{take}.wav')) as w:
            x=array.array('h',w.readframes(w.getnframes()))
        if take=='01':
            base=x
        assert x[:bar(17)]==base[:bar(17)] and x[bar(21):]==base[bar(21):]
        clip=x[bar(16):bar(24)]
        for i in range(3600):
            clip[i]=int(clip[i]*i/3600)
            clip[-1-i]=int(clip[-1-i]*i/3600)
        out.writeframes(clip.tobytes()+bytes(2*(15*48000-len(clip))))
