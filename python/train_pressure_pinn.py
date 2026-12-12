"""Fit a 1D pore-pressure diffusion model to calibrated trial measurements.
CSV columns trial_id,time_s,depth_m,pressure_kpa. Hold out entire trials.
Usage: python train_pressure_pinn.py input.csv held-out-id output.json --cv 0.0001
"""
import argparse,csv,json,math
from pathlib import Path
import numpy as np
import torch
from torch import nn

def train(args):
    with open(args.csv,newline='') as f: rows=list(csv.DictReader(f))
    def arrays(part):
        x=np.array([[float(r['time_s']),float(r['depth_m'])] for r in part],dtype='float32')
        y=np.array([float(r['pressure_kpa']) for r in part],dtype='float32')[:,None]
        if not len(y) or not np.isfinite(x).all() or not np.isfinite(y).all() or (x<0).any():
            raise ValueError('Both splits need finite measurements at nonnegative times and depths')
        return torch.tensor(x),torch.tensor(y)
    train_x,y=arrays([r for r in rows if r['trial_id']!=args.holdout])
    test_x,target=arrays([r for r in rows if r['trial_id']==args.holdout])
    lo=train_x.amin(0);span=train_x.amax(0)-lo
    if (span<=0).any() or args.cv<=0:raise ValueError('Vary depth and time and supply positive calibrated diffusivity in m²/s')
    torch.manual_seed(25)
    x=((train_x-lo)/span).requires_grad_()
    net=nn.Sequential(nn.Linear(2,12),nn.Tanh(),nn.Linear(12,12),nn.Tanh(),nn.Linear(12,1))
    avg=y.mean();scale=y.std(unbiased=False).clamp(min=.01);opt=torch.optim.Adam(net.parameters(),lr=.006)
    for _ in range(args.epochs):
        pred=net(x);grad=torch.autograd.grad(pred.sum(),x,create_graph=True)[0]
        dzz=torch.autograd.grad(grad[:,1].sum(),x,create_graph=True)[0][:,1]
        residual=grad[:,0]-args.cv*span[0]/span[1]**2*dzz
        loss=((pred-(y-avg)/scale)**2).mean()+.1*(residual**2).mean()
        opt.zero_grad();loss.backward();opt.step()
    with torch.no_grad():
        test=net((test_x-lo)/span)*scale+avg
        mae=(test-target).abs().mean().item()
    if not math.isfinite(mae):raise ValueError('Unstable fit')
    model=dict(version=1,kind='pressure_diffusion',holdout=args.holdout,mae_kpa=mae,
        cv_m2_s=args.cv,lo=lo.tolist(),span=span.tolist(),mean=avg.item(),scale=scale.item(),
        layers=[dict(w=l.weight.detach().tolist(),b=l.bias.detach().tolist()) for l in net if isinstance(l,nn.Linear)])
    Path(args.output).write_text(json.dumps(model,allow_nan=False))
    print('Held-out trial MAE (kPa)',mae)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('csv');p.add_argument('holdout');p.add_argument('output')
    p.add_argument('--cv',type=float,required=True);p.add_argument('--epochs',type=int,default=600);train(p.parse_args())
