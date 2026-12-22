"""Lake, at Six. Original score and interaction foley. 100 bpm / 20 bars."""
import numpy as np, wave
from math import pi
sr=48000
mix=np.zeros((sr*48,2))
rng=np.random.default_rng(2106)
tau=pi*2
def clock(length):
    return np.arange(int(length*sr))/sr
def put(start,y,vol,pan=0,send=0):
    for dt,level,p in [(0,1,pan),(.153,send,-.6),(.304,send*.61,.6),(.451,send*.29,-pan)]:
        if not level:continue
        i=int((start+dt)*sr)
        if i>=len(mix):continue
        n=min(len(y),len(mix)-i)
        mix[i:i+n]+=y[:n,None]*(np.sqrt([(1-p)*.5,(1+p)*.5])*vol*level)
def note(a,n,d,v,pan=0,kind='keys'):
    t=clock(d+.16)
    f=440*2**((n-69)/12)
    x=t*tau*f
    if kind=='bass':
        z=np.sin(x+.24*np.sin(x)*np.exp(-t*6))+.28*np.sin(2*x)+.12*np.sin(3*x)
        env=np.exp(-t*2)*(1-np.exp(-t*225))
    elif kind=='glass':
        z=np.sin(x+.3*np.sin(x*2)*np.exp(-t*14))+.23*np.sin(x*2.005)*np.exp(-t*8)+.1*np.sin(x*3.99)*np.exp(-t*9)
        env=np.exp(-t*3.9)*(1-np.exp(-t*680))
    else:
        z=.66*np.sin(x+.65*np.sin(x*2)*np.exp(-t*6))+.34*np.sin(x*1.003)+.16*np.sin(x*2)*np.exp(-t*3)
        env=np.exp(-t*1.72)*(1-np.exp(-t*152))
    put(a,z*env*np.clip((d+.16-t)/.16,0,1)**2,v,pan,0 if kind=='bass' else .17)
def sweep(a,d,f,end,v,p=0):
    t=clock(d)
    put(a,np.sin(tau*t*(f+.5*(end-f)*t/d))*np.sin(pi*t/d)**.55*np.exp(-t*2/d),v,p,.12)
def dust(a,d,v,p=0,thin=False):
    t=clock(d);s=rng.normal(size=len(t))
    z=np.diff(s,prepend=0)*.46 if thin else np.convolve(s,np.ones(8)/3,'same')
    put(a,z*np.exp(-t*7/d)*(1-np.exp(-t*1300)),v,p)
def kick(a,v):
    t=clock(.32)
    put(a,np.sin(2*pi*(57*t+2.42*(1-np.exp(-42*t))))*np.exp(-t*16)*(1-np.exp(-t*980)),v)
def air(b,d,v,p=0):
    t=clock(d);z=np.convolve(rng.normal(size=len(t)),np.hanning(59)/5,'same')
    put(b-d*.66,z*np.sin(pi*t/d)**3,v,p)
chords=[(38,[54,57,61,64]),(35,[54,57,62,66]),(31,[50,54,57,59]),(33,[52,55,59,62]),
        (42,[52,57,61,64]),(35,[50,54,57,61]),(31,[50,54,57,59]),(33,[52,55,59,62]),
        (38,[54,57,61,64]),(35,[54,57,62,66]),(31,[50,54,57,59]),(33,[52,55,59,62]),
        (38,[54,57,61,64]),(42,[52,57,61,64]),(35,[50,54,57,61]),(33,[52,55,59,62]),
        (31,[50,54,57,59]),(33,[52,55,59,62]),(38,[54,57,61,64]),(38,[54,57,61,64,69])]
mel=[[69,73,76,78],[78,76,74,73],[71,74,78,81],[76,0,0,0],
     [76,73,69,0],[71,73,74,78],[74,71,69,66],[69,73,0,0],
     [0,0,0,0],[66,69,71,74],[78,74,71,69],[71,73,76,73],
     [69,73,76,78],[81,78,76,73],[74,78,81,85],[83,81,76,73],
     [71,74,78,81],[76,73,71,69],[66,69,73,76],[74,0,0,0]]
for i,(bass,keys) in enumerate(chords):
    a=i*2.4
    level=.62 if i>=16 else (.67 if i in (3,7,8) else 1.)
    for j,n in enumerate(keys):
        if i!=8:
            note(a+.018*j,n,1.55,.107*level,(-.58+j*.36))
            if i not in (3,7,17,18,19):note(a+1.49+.012*j,n,.53,.054*level,(-.5+j*.31))
    if i!=8:
        note(a,bass,1.14,.26*level,kind='bass')
        if i not in (3,7,18,19):note(a+1.51,bass+7,.56,.16*level,kind='bass')
    for j,n in enumerate(mel[i]):
        b=[.02,.46,.93,1.82] if i%2==0 else [.03,.63,.94,1.53]
        if n:note(a+b[j],n,.83 if j<3 else .54,[.148,.104,.113,.10][j]*level,.24*(-1)**j,'glass')
    if i in [1,2,4,5,6,9,10,11,12,13,14,15,16]:
        for j in range(8):
            offset=.3*j+.026*(j%2)
            dust(a+offset,.083,.036*level*(1 if j%2 else .64),.28*(-1)**j,True)
        for j in (.612,1.807):
            dust(a+j,.156,.085*level,-.19);sweep(a+j,.079,235,185,.084*level)
        for j in (0,1.21,2.09):
            kick(a+j,(.24 if j==0 else .154)*level)
    if i==8:
        for j,n in enumerate(keys):note(20.12+j*.036,n,1.18,.089,j*.31-.52)
# Leave room in the arrangement for two glass knocks. Same modes as KnockSound.wav.
for i,a in enumerate([8.63,9.19]):
    t=clock(.108)
    z=np.zeros_like(t)
    for f,w,d in [(390,.18,.082),(1060,.09,.069),(2380,.06,.04),(3470,.035,.088)]:
        env=np.where(t<.002,t/.002,np.clip((d-t)/(d-.002),0,1))
        z+=.0001*(w/.0001)**env*np.sin(tau*f*t*(1+.1*i))
    put(a,z,2.4,-.28,.092);sweep(a,.12,170,84,.27,-.25)
for a in [1.50,11.74,21.12,25.2,29.05,34.83]:
    dust(a,.047,.137);sweep(a,.056,1210,675,.17);sweep(a+.034,.045,890,670,.1)
for a in (2.01,4.55,7.08,12.25,18.64,21.6,24,27.61,29.6,33.61,38.97,40.54,44.46):air(a,.67,.054)
for j in range(10):
    sweep(5.45+j*.17,.093,235+(j%2)*33,116,.14+.01*j,.52-j*.06)
for j in range(5):
    sweep(14+j*.16,.081,241,146,.12,.34-j*.16)
for j in range(9):
    sweep(15.39+.054*j,.075,580+43*j,1070+52*j,.055,-.23)
for a in [16.36,16.77]:
    sweep(a,.139,336,771,.19);sweep(a+.085,.113,681,1182,.121)
sweep(10.02,.145,482,915,.178,.4)
sweep(19.08,.139,560,1090,.18);sweep(19.26,.12,998,740,.15)
for a,n in [(21.13,78),(21.23,81),(26.86,83),(31.2,81),(31.34,85),(31.48,90),(45.49,81),(45.68,86)]:
    note(a,n,.84,.147,0,'glass')
for i in range(6):sweep(31.22+i*.30,.14,223,447,.147,.16*(-1)**i)
for i in range(8):dust(25.25+i*.19,.117,.055,-.32+i*.08)
sweep(22.49,.17,241,334,.15)
# Short stereo room and a gentle peak limiter.
for lag,g in [(2147,.071),(3337,.053),(5342,.042),(8073,.032)]:
    mix[lag:]+=mix[:-lag,::-1]*g
mix=np.tanh(1.8*mix)*.89
mix[-sr:]*=np.linspace(1,0,sr)[:,None]**1.4
print('peak, rms dB',20*np.log10(np.max(abs(mix))),20*np.log10(np.mean(mix**2)**.5))
with wave.open('build/promo/score.wav','wb') as out:
    out.setparams((2,2,sr,0,'NONE',''))
    out.writeframes((mix*32767).astype('<i2').tobytes())
