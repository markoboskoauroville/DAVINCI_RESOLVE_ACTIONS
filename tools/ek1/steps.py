import sys,wave,numpy as np
w=wave.open(sys.argv[1]); sw=w.getsampwidth(); ch=w.getnchannels(); sr=w.getframerate(); b=w.readframes(w.getnframes())
if sw==3:
    a=np.frombuffer(b,np.uint8).reshape(-1,3); x=(a[:,0].astype(np.int32)|(a[:,1].astype(np.int32)<<8)|(a[:,2].astype(np.int8).astype(np.int32)<<16))/2**23
elif sw==4: x=np.frombuffer(b,np.int32)/2**31
else: x=np.frombuffer(b,np.int16)/2**15
x=x.reshape(-1,ch)[:,0]; W=sr//20; hop=sr//200   # 50 ms window: both tones orthogonal; 5 ms hop
win=np.exp(-2j*np.pi*1000*np.arange(len(x))/sr)*x; c=np.concatenate([[0],np.cumsum(win)])
i=np.arange(0,len(x)-W,hop); L=20*np.log10(np.abs(c[i+W]-c[i])*2/W+1e-7)
out=[];st=round(L[0],1);k=0
while k<len(L):
    if abs(L[k]-st)>.25:
        j=k
        while j+4<len(L) and abs(L[j+4]-L[j])>.05: j+=1
        st=L[j]; out.append((round((i[k]+W/2)/sr,3),round(float(st),1))); k=j
    k+=1
print(len(out),out[:80])
