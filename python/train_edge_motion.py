"""Fit a small binary MLP to trial-labelled bench motion. No sample labels are invented."""
import argparse,csv,math
from pathlib import Path
import numpy as np
FEATURES=['accel_rms_ms2','jerk_rms_ms3','sw_edges','mic_rms']

def train(path,holdout,out):
    with open(path,newline='') as f:rows=list(csv.DictReader(f))
    def split(test):
        sub=[r for r in rows if (r['trial_id']==holdout)==test]
        x=np.array([[float(r[k]) for k in FEATURES] for r in sub])
        y=np.array([int(r['label']) for r in sub]).reshape(-1,1)
        if not len(sub) or set(y.ravel())!={0,1} or not np.isfinite(x).all():
            raise ValueError('Use complete windows and both labelled classes in each trial split')
        return x,y
    x,y=split(False);xt,yt=split(True)
    mean=x.mean(0);std=x.std(0).clip(.0001);x=(x-mean)/std
    rng=np.random.default_rng(11);w=rng.normal(0,.2,(4,8));b=np.zeros(8);v=rng.normal(0,.2,(8,1));c=0.
    def sigmoid(z):return 1/(1+np.exp(-np.clip(z,-35,35)))
    for _ in range(1100):
        h=np.tanh(x@w+b);p=sigmoid(h@v+c);e=(p-y)/len(y);dh=(e@v.T)*(1-h*h)
        w-=.1*(x.T@dh+.001*w);b-=.1*dh.sum(0);v-=.1*(h.T@e+.001*v);c-=.1*e.sum()
    pred=sigmoid(np.tanh(((xt-mean)/std)@w+b)@v+c)>=.5
    print('Held-out trial',holdout,'TP FP TN FN',*[int(((pred==a)&(yt==d)).sum()) for a,d in [(1,1),(1,0),(0,0),(0,1)]])
    def arr(name,x):return 'static const float '+name+'[]={'+','.join(format(float(n),'.9e')+'f' for n in np.ravel(x))+'};\n'
    code='#pragma once\n#include <math.h>\n'+''.join(arr(k,a) for k,a in [('mu',mean),('sd',std),('w1',w),('b1',b),('w2',v),('b2',[c])])
    code+='inline float motionScore(const float f[4]){float z=b2[0];for(int j=0;j<8;j++){float h=b1[j];for(int i=0;i<4;i++)h+=(f[i]-mu[i])/sd[i]*w1[i*8+j];z+=w2[j]*tanhf(h);}return 1.f/(1.f+expf(-z));}\n'
    Path(out).write_text(code)
    print('Trained parameter payload:',4*(4+4+32+8+8+1),'bytes')
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('csv');p.add_argument('holdout');p.add_argument('output');a=p.parse_args();train(a.csv,a.holdout,a.output)
