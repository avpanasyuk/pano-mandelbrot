import numpy as np
def mu(B, nx=640, ny=360, maxit=600):
    t=complex(-0.743643887037151,0.131825904205330); w=0.02
    x=np.linspace(-.5,.5,nx)*w; y=np.linspace(-.5,.5,ny)*w*ny/nx
    c=(t+x[None,:]+1j*y[:,None]).ravel(); z=np.zeros_like(c); m=np.full(c.shape,np.nan); idx=np.arange(c.size)
    for n in range(maxit):
        z[idx]=z[idx]**2+c[idx]; o=np.abs(z[idx])**2>B
        k=idx[o]; m[k]=n+1-np.log2(np.log2(np.abs(z[k]))); idx=idx[~o]
    return m
ref=mu(1e12)
for B in (4,16,64,256,65536):
    d=mu(B)-ref; d=d[np.isfinite(d)]
    print('bailout |z|^2>%-6g  minus the 1e12 one: mean %.4f  std %.4f  min %.3f max %.3f'%(B,d.mean(),d.std(),d.min(),d.max()))
