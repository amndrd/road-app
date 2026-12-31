# n{k}.out (Lambert) -> niveaux en microdegrés, rangés par case de 0,005° x 0,008°
import sys,pickle,collections
from l72 import inv
k=int(sys.argv[1]);C={}
def ll(x,y):
    i,j=int(x//400),int(y//400);c=C.get((i,j))
    if c is None:
        c=C[i,j]=[inv(i*400+a*400,j*400+b*400) for a,b in((0,0),(1,0),(0,1),(1,1))]
    u,v=x/400-i,y/400-j;w=((1-u)*(1-v),u*(1-v),(1-u)*v,u*v)
    return round(sum(a*p[1] for a,p in zip(w,c))*1e6),round(sum(a*p[0] for a,p in zip(w,c))*1e6)
T=collections.defaultdict(list);cur=None
def flush():
    if not cur or not cur[2]:return
    xs=[p[0] for r in cur[2] for p in r];ys=[p[1] for r in cur[2] for p in r]
    for a in range(min(xs)//8000,max(xs)//8000+1):
        for b in range(min(ys)//5000,max(ys)//5000+1):T[a,b].append(cur)
for l in open(f"n{k}.out"):
    w=l.split()
    if w[0]=="L":flush();cur=(max(float(w[2]),0),float(w[3]),[])
    else:v=list(map(float,w[1:]));cur[2].append([ll(x,y) for x,y in zip(v[::2],v[1::2])])
flush();pickle.dump(dict(T),open(f"p{k}.pkl","wb"),-1)
if k==0:
    import random;from l72 import fwd
    x,y=148123.4,170987.6;a,b=ll(x,y);X,Y=fwd(b/1e6,a/1e6);print("erreur",round(X-x,3),round(Y-y,3))
