"""Compare the original and clean takes, and audition the R3 difference."""
import array, wave, math
rate=48000
def read(name):
    with wave.open('build/fireflies-'+name+'.wav') as f:
        assert f.getparams()[:3]==(1,2,rate)
        return array.array('h',f.readframes(f.getnframes()))
def write(name,x):
    with wave.open('build/fireflies-'+name+'.wav','wb') as f:
        f.setparams((1,2,rate,0,'NONE',''))
        f.writeframes(x.tobytes())
def clip(x,t):
    y=x[int(t*rate):int(t*rate)+int(9.6*rate)]
    for i in range(2400):
        y[i]=int(y[i]*i/2400)
        y[-1-i]=int(y[-1-i]*i/2400)
    y.extend(array.array('h',[0])*19200)
    return y
for r in ['r1','r2','r3']:
    old,new=read(r),read(r+'-clean')
    assert len(old)==len(new) and old[:6*rate]==new[:6*rate] and old[-4*rate:]==new[-4*rate:]
    start=7*rate
    delta=[a-b for a,b in zip(old[start:16*rate],new[start:16*rate])]
    rms=lambda x:math.sqrt(sum(v*v for v in x)/len(x))
    print(r,'difference relative to mix',round(20*math.log10(rms(delta)/rms(old[start:16*rate])),1),'dB')
write('r3-air-check',clip(old,6.4)+clip(new,6.4)+clip(old,32)+clip(new,32))
assert max(map(abs,delta))*10 < 32768
write('r3-difference',array.array('h',(10*x for x in delta)))
