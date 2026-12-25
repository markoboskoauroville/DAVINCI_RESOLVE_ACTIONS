import subprocess,time
Q="ref:w0/8/36/0/4"
def r(*a):
    t=time.time(); p=subprocess.run(["macro",*a],capture_output=True,text=True); return round((time.time()-t)*1000),(p.stdout+p.stderr).replace("\n"," ")[:110]
for v in (7000,6000,7000,6000):
    print(round(time.time(),2),v,r("ax-set","Resolve",str(v),Q),r("ax-get","Resolve",Q)); time.sleep(1.0)
print("trim +1", r("ax-menu","Resolve","Clip > Audio Operations > Trim Audio Levels > Increase by 1 dB"))
