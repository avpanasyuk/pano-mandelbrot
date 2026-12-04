"""Stress the Pano loader (Linux host; run it on an isolated link, the broadcast bursts flood the segment): sessions closed or
reset by the client, frames of 540 to 1472 B payload, then two verifies of ldr_fix.bin at 0x40000 under that load. The stock
loader hangs in it; the patched one passes.
usage: ldr_stress.py <loader address> <broadcast address>"""
import socket, struct, subprocess, sys, time, random, threading
H, B = sys.argv[1], sys.argv[2]
def sess(n=8):
    s=socket.create_connection((H,23),timeout=n); s.settimeout(n); b=b""
    while not b.endswith(b"ldr> "):
        c=s.recv(999)
        if not c: raise OSError("closed")
        b+=c
    return s
def ping(n=20,i=0.05):
    o=subprocess.run(["ping","-c",str(n),"-i",str(i),"-W","1",H],capture_output=True,text=True).stdout
    return [l for l in o.splitlines() if "received" in l][0].split(",")[1].strip()
def ok(tag):
    t=time.time(); s=sess(); s.sendall(b"exit\r"); time.sleep(.3); s.close(); print(tag,"session ok %.2fs, ping %s"%(time.time()-t,ping()),flush=True)
ok("start")
for k in range(40): s=sess(); s.close()
ok("40 sessions closed by client (FIN)")
for k in range(40):
    s=sess(); s.setsockopt(socket.SOL_SOCKET,socket.SO_LINGER,struct.pack("ii",1,0)); s.close()
ok("40 sessions reset by client (RST)")
old=[]
for k in range(12): old.append(sess())
ok("12 sessions opened over each other and left open")
for s in old: s.close()
for k in range(40):
    s=sess(); s.sendall(b"exit\r"); s.close()
ok("40 exits closed at once")
u=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); u.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1)
def burst(dst,n,gap,sizes):
    for k in range(n):
        u.sendto(random.randbytes(random.choice(sizes)),(dst,1900+k%50)); time.sleep(gap)
for dst,name in ((B,"broadcast"),(H,"unicast")):
    for size in (540,551,556,600,700,1024,1400,1472): burst(dst,200,.004,[size]); ok("%s 200 x %d B payload"%(name,size))
burst(B,20000,.002,list(range(500,1473))); ok("broadcast 20000 random sizes at ~500/s")
burst(B,20000,.0001,list(range(500,1473))); time.sleep(1); ok("broadcast 20000 random sizes, fast")
stop=[False]
def bg():
    while not stop[0]: burst(B,20,.005,[1472,700,600])
t=threading.Thread(target=bg); t.start()
for k in range(2):
    s=sess(); s.settimeout(180); s.sendall(b"verify ldr_fix.bin 0x40000\r"); b=b""
    while not b.endswith(b"ldr> "): b+=s.recv(9999)
    print("verify under load:",b[-60:],flush=True); s.sendall(b"exit\r"); time.sleep(.3); s.close()
stop[0]=True; t.join(); ok("end"); print("ping -s 1400 (fragments off):",subprocess.run(["ping","-c","5","-s","1400","-M","do","-W","1",H],capture_output=True,text=True).stdout.splitlines()[-2])
